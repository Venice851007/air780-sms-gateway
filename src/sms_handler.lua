-- 短信监听（全量转发、长短信自动合并）+ 异步持久化推送队列
local config = require("config")
local store = require("store")
local feishu = require("feishu")
local net_guard = require("net_guard")

local sms_handler = {}

local last_push_ok = true
local recent_sig = ""
local recent_sig_ts = 0

function sms_handler.is_healthy()
    return last_push_ok and store.queue_len() == 0
end

local function format_sms_time(metas)
    if type(metas) == "table" and metas.year and metas.mon and metas.day then
        local y = tonumber(metas.year) or 0
        if y < 100 then
            y = y + 2000
        end
        return string.format(
            "%04d-%02d-%02d %02d:%02d:%02d",
            y,
            tonumber(metas.mon) or 1,
            tonumber(metas.day) or 1,
            tonumber(metas.hour) or 0,
            tonumber(metas.min) or 0,
            tonumber(metas.sec) or 0
        )
    end
    return os.date("%Y-%m-%d %H:%M:%S")
end

local function on_new_sms(num, txt, metas)
    num = tostring(num or "未知号码")
    txt = tostring(txt or "")
    local now = os.time() or 0

    -- 防止极端情况下基站/底层在 2 秒内重复投递完全相同的一条短信
    local sig = num .. "|" .. txt
    if sig == recent_sig and math.abs(now - recent_sig_ts) <= 2 then
        log.warn("sms", "duplicate sms within 2s ignored from", num)
        return
    end
    recent_sig = sig
    recent_sig_ts = now

    local csq = 0
    if mobile and mobile.csq then
        local ok, v = pcall(mobile.csq)
        if ok and v then csq = v end
    end

    local item = {
        num = num,
        txt = txt,
        recv_time = format_sms_time(metas),
        csq = csq,
        ts = now,
    }

    log.info("sms", "RX from:", num, "len:", #txt, "time:", item.recv_time)
    store.inc_rx()
    local qlen = store.enqueue_sms(item)
    log.info("sms", "enqueued, queue_len:", qlen)

    -- 立即唤醒后台推送协程
    sys.publish("SMS_QUEUE_WAKE")
end

function sms_handler.init()
    if not sms then
        log.error("sms", "sms library is NOT compiled in this firmware!")
        return
    end

    -- 启用长短信自动拼接（默认 true，显式确保）
    if sms.autoLong then
        pcall(sms.autoLong, true)
    end

    sms.setNewSmsCb(on_new_sms)
    sys.subscribe("SMS_INC", on_new_sms)
    log.info("sms", "SMS listener registered (autoLong + SMS_INC enabled)")

    -- 后台串行发送协程：从持久化队列取短信并推送飞书，失败自动指数退避重试
    sys.taskInit(function()
        local retry_sec = config.retry_base_sec

        while true do
            local item = store.peek_sms()
            if not item then
                last_push_ok = true
                retry_sec = config.retry_base_sec
                -- 无待发消息时休眠等待新短信事件
                sys.waitUntil("SMS_QUEUE_WAKE", 30000)
            else
                if not net_guard.is_ready() then
                    log.info("sms", "waiting for cellular IP_READY, pending:", store.queue_len())
                    sys.waitUntil("NET_ONLINE", 10000)
                else
                    -- 确保时间已校准（飞书签名校验要求时间戳误差 <= 1小时）
                    if not net_guard.is_time_valid() then
                        log.info("sms", "time not synced yet, requesting SNTP...")
                        net_guard.sync_time()
                        sys.waitUntil("TIME_READY", 10000)
                    end

                    local ok, err = feishu.send_sms(item)
                    if ok then
                        store.pop_sms()
                        store.inc_tx()
                        net_guard.report_http_result(true)
                        last_push_ok = true
                        retry_sec = config.retry_base_sec
                        log.info("sms", "forwarded to feishu ok, remaining:", store.queue_len())
                        -- 两条短信间轻微间隔，避免触发飞书限频
                        sys.wait(400)
                    else
                        store.inc_fail()
                        net_guard.report_http_result(false)
                        last_push_ok = false
                        log.warn("sms", "forward failed:", err, "retry in", retry_sec, "s")
                        -- 等待退避时间，期间若网络重连或新短信到来则可提前唤醒
                        sys.waitUntil("NET_ONLINE", retry_sec * 1000)
                        retry_sec = math.min(retry_sec * 2, config.retry_max_sec)
                    end
                end
            end
        end
    end)
end

return sms_handler
