-- 飞书自定义群机器人推送模块（支持 HMAC-SHA256 签名校验 + 交互卡片 + 验证码高亮）
local config = require("config")
local store = require("store")

local feishu = {}

local function safe_call(fn, fallback)
    if type(fn) ~= "function" then
        return fallback
    end
    local ok, val = pcall(fn)
    if ok and val ~= nil and val ~= "" then
        return val
    end
    return fallback
end

local function get_imei_short()
    local imei = safe_call(mobile and mobile.imei, "")
    if type(imei) == "string" and #imei >= 4 then
        return imei:sub(-4)
    end
    return "----"
end

-- 转义飞书卡片 lark_md 中可能破坏排版的特殊字符（保留中文与常规标点）
local function escape_md(s)
    s = tostring(s or "")
    s = s:gsub("\\", "\\\\")
    s = s:gsub("%*", "\\*")
    s = s:gsub("_", "\\_")
    s = s:gsub("`", "\\`")
    return s
end

-- 识别短信中的 4~8 位验证码
local function extract_otp(txt)
    if not config.enable_otp_highlight or type(txt) ~= "string" then
        return nil
    end
    local lower = txt:lower()
    local has_kw =
        txt:find("验证码", 1, true)
        or txt:find("校验码", 1, true)
        or txt:find("动态码", 1, true)
        or txt:find("安全码", 1, true)
        or txt:find("确认码", 1, true)
        or txt:find("登录码", 1, true)
        or txt:find("激活码", 1, true)
        or txt:find("随机码", 1, true)
        or txt:find("口令", 1, true)
        or lower:find("code", 1, true)
        or lower:find("otp", 1, true)
        or lower:find("pin", 1, true)
    if not has_kw then
        return nil
    end

    -- 在关键词附近或全文中寻找独立的 4~8 位数字（排除 11 位手机号和 4 位年份如 2026）
    local padded = " " .. txt .. " "
    for pre, digits, post in padded:gmatch("([^%d])(%d%d%d%d%d?%d?%d?%d?)([^%d])") do
        local n = #digits
        if n >= 4 and n <= 8 then
            local num_val = tonumber(digits)
            local looks_like_year = (n == 4 and num_val and num_val >= 2020 and num_val <= 2039 and (post == "年" or post == "-" or post == "/"))
            if not looks_like_year then
                return digits
            end
        end
    end
    return nil
end

-- 生成飞书自定义机器人签名：HMAC-SHA256(key = timestamp .. "\n" .. secret, msg = "") -> Base64
-- 注意 LuatOS crypto.hmac_sha256(data, key) 参数顺序为 (data, key) 且返回十六进制字符串
function feishu.make_sign(ts_str, secret)
    if not secret or secret == "" then
        return nil
    end
    if not crypto or not crypto.hmac_sha256 then
        log.error("feishu", "crypto.hmac_sha256 unavailable")
        return nil
    end
    local string_to_sign = ts_str .. "\n" .. secret
    local hex = crypto.hmac_sha256("", string_to_sign)
    if type(hex) ~= "string" or #hex == 0 then
        return nil
    end
    return hex:fromHex():toBase64()
end

-- 通用发送飞书交互卡片
function feishu.send_card(title, template_color, elements)
    local webhook = store.get_webhook()
    if not webhook or webhook == "" then
        return false, "webhook_empty"
    end

    local ts = os.time()
    local ts_str = tostring(ts)
    local secret = store.get_secret()

    local payload = {
        msg_type = "interactive",
        card = {
            config = {
                wide_screen_mode = true,
                enable_forward = true,
            },
            header = {
                title = {
                    tag = "plain_text",
                    content = title,
                },
                template = template_color or "blue",
            },
            elements = elements,
        },
    }

    if secret and secret ~= "" then
        local sign = feishu.make_sign(ts_str, secret)
        if not sign then
            return false, "sign_failed"
        end
        payload.timestamp = ts_str
        payload.sign = sign
    end

    local ok_enc, body_json = pcall(json.encode, payload)
    if not ok_enc or not body_json then
        return false, "json_encode_failed"
    end

    local headers = {
        ["Content-Type"] = "application/json; charset=utf-8",
    }

    log.info("feishu", "POST webhook, len:", #body_json, "ts:", ts_str)
    local code, _, resp_body = http.request(
        "POST",
        webhook,
        headers,
        body_json,
        { timeout = config.http_timeout_ms }
    ).wait()

    if code ~= 200 then
        log.warn("feishu", "http error code:", code, "body:", tostring(resp_body):sub(1, 200))
        return false, "http_" .. tostring(code)
    end

    if type(resp_body) == "string" and #resp_body > 0 then
        local ok_dec, resp = pcall(json.decode, resp_body)
        if ok_dec and type(resp) == "table" then
            if resp.code == 0 or resp.StatusCode == 0 then
                log.info("feishu", "send ok")
                return true, "ok"
            end
            local err_msg = string.format("feishu_err_%s:%s", tostring(resp.code or resp.StatusCode), tostring(resp.msg or resp.StatusMessage))
            log.warn("feishu", "api rejected:", err_msg)
            return false, err_msg
        end
    end

    log.info("feishu", "http 200 raw resp:", tostring(resp_body):sub(1, 120))
    return true, "ok"
end

-- 推送新短信卡片
function feishu.send_sms(item)
    local alias = store.get_alias()
    local num = tostring(item.num or "未知号码")
    local txt = tostring(item.txt or "")
    local recv_time = tostring(item.recv_time or os.date("%Y-%m-%d %H:%M:%S"))
    local csq = item.csq or safe_call(mobile and mobile.csq, 0)
    local otp = extract_otp(txt)

    local elements = {}

    if otp then
        table.insert(elements, {
            tag = "div",
            text = {
                tag = "lark_md",
                content = "**验证码：` " .. otp .. " `**",
            },
        })
        table.insert(elements, { tag = "hr" })
    end

    table.insert(elements, {
        tag = "div",
        fields = {
            {
                is_short = true,
                text = {
                    tag = "lark_md",
                    content = "**发件人**\n" .. escape_md(num),
                },
            },
            {
                is_short = true,
                text = {
                    tag = "lark_md",
                    content = "**接收时间**\n" .. escape_md(recv_time),
                },
            },
        },
    })

    table.insert(elements, {
        tag = "div",
        text = {
            tag = "lark_md",
            content = "**短信内容**\n" .. escape_md(txt),
        },
    })

    table.insert(elements, { tag = "hr" })

    local pending = store.queue_len()
    table.insert(elements, {
        tag = "note",
        elements = {
            {
                tag = "plain_text",
                content = string.format(
                    "设备: %s | IMEI:*%s | CSQ:%s | 待发:%d",
                    alias,
                    get_imei_short(),
                    tostring(csq),
                    math.max(0, pending - 1)
                ),
            },
        },
    })

    local title = otp and ("🔑 验证码短信 · " .. alias) or ("📩 新短信 · " .. alias)
    local color = otp and "turquoise" or "blue"
    return feishu.send_card(title, color, elements)
end

-- 推送开机上线卡片
function feishu.send_boot_notice(uptime_sec)
    local alias = store.get_alias()
    local imei = safe_call(mobile and mobile.imei, "未知")
    local iccid = safe_call(mobile and mobile.iccid, "未知")
    local phone = safe_call(mobile and mobile.number, "SIM未写入")
    local csq = safe_call(mobile and mobile.csq, 0)
    local rsrp = safe_call(mobile and mobile.rsrp, 0)
    local ip = safe_call(socket and socket.localIP, "未知")
    local bsp = safe_call(rtos and rtos.bsp, "Air780EPM")
    local fw = safe_call(rtos and rtos.version, "unknown")
    local stats = store.get_stats()

    local elements = {
        {
            tag = "div",
            fields = {
                {
                    is_short = true,
                    text = {
                        tag = "lark_md",
                        content = "**模组型号**\n" .. escape_md(bsp) .. " (" .. escape_md(fw) .. ")",
                    },
                },
                {
                    is_short = true,
                    text = {
                        tag = "lark_md",
                        content = "**上线时间**\n" .. os.date("%Y-%m-%d %H:%M:%S"),
                    },
                },
                {
                    is_short = true,
                    text = {
                        tag = "lark_md",
                        content = "**信号质量**\nCSQ: " .. tostring(csq) .. " / RSRP: " .. tostring(rsrp) .. " dBm",
                    },
                },
                {
                    is_short = true,
                    text = {
                        tag = "lark_md",
                        content = "**蜂窝 IP**\n" .. escape_md(tostring(ip)),
                    },
                },
                {
                    is_short = true,
                    text = {
                        tag = "lark_md",
                        content = "**IMEI**\n" .. escape_md(tostring(imei)),
                    },
                },
                {
                    is_short = true,
                    text = {
                        tag = "lark_md",
                        content = "**ICCID**\n" .. escape_md(tostring(iccid)),
                    },
                },
            },
        },
        { tag = "hr" },
        {
            tag = "note",
            elements = {
                {
                    tag = "plain_text",
                    content = string.format(
                        "本机号:%s | 脚本:v%s | 历史转发:%d | 待补发:%d | 启动耗时:%ds",
                        tostring(phone),
                        config.project_version,
                        stats.tx,
                        stats.pending,
                        tonumber(uptime_sec) or 0
                    ),
                },
            },
        },
    }

    return feishu.send_card("🟢 短信转发器已上线 · " .. alias, "green", elements)
end

-- 推送每日心跳卡片
function feishu.send_heartbeat(uptime_sec)
    local alias = store.get_alias()
    local csq = safe_call(mobile and mobile.csq, 0)
    local rsrp = safe_call(mobile and mobile.rsrp, 0)
    local ip = safe_call(socket and socket.localIP, "未知")
    local stats = store.get_stats()

    local up = tonumber(uptime_sec) or 0
    local days = math.floor(up / 86400)
    local hours = math.floor((up % 86400) / 3600)
    local mins = math.floor((up % 3600) / 60)
    local uptime_str = string.format("%d天 %d小时 %d分", days, hours, mins)

    local lua_mem_str = "未知"
    if rtos and rtos.meminfo then
        local ok, total, used = pcall(rtos.meminfo, "lua")
        if ok and total and used then
            lua_mem_str = string.format("%.1f / %.1f KB", used / 1024, total / 1024)
        end
    end

    local elements = {
        {
            tag = "div",
            fields = {
                {
                    is_short = true,
                    text = {
                        tag = "lark_md",
                        content = "**汇报时间**\n" .. os.date("%Y-%m-%d %H:%M:%S"),
                    },
                },
                {
                    is_short = true,
                    text = {
                        tag = "lark_md",
                        content = "**连续运行时长**\n" .. uptime_str,
                    },
                },
                {
                    is_short = true,
                    text = {
                        tag = "lark_md",
                        content = "**信号强度**\nCSQ: " .. tostring(csq) .. " / RSRP: " .. tostring(rsrp) .. " dBm",
                    },
                },
                {
                    is_short = true,
                    text = {
                        tag = "lark_md",
                        content = "**短信统计**\n收到 " .. tostring(stats.rx) .. " 条 / 已转发 " .. tostring(stats.tx) .. " 条",
                    },
                },
                {
                    is_short = true,
                    text = {
                        tag = "lark_md",
                        content = "**队列与重试**\n待发 " .. tostring(stats.pending) .. " 条 / 累计失败 " .. tostring(stats.fail) .. " 次",
                    },
                },
                {
                    is_short = true,
                    text = {
                        tag = "lark_md",
                        content = "**内存 / IP**\nLua " .. lua_mem_str .. "\nIP " .. escape_md(tostring(ip)),
                    },
                },
            },
        },
        { tag = "hr" },
        {
            tag = "note",
            elements = {
                {
                    tag = "plain_text",
                    content = string.format("设备: %s | IMEI:*%s | 状态正常", alias, get_imei_short()),
                },
            },
        },
    }

    return feishu.send_card("💓 每日状态心跳 · " .. alias, "wathet", elements)
end

-- 手动测试消息
function feishu.send_test()
    local alias = store.get_alias()
    local csq = safe_call(mobile and mobile.csq, 0)
    local elements = {
        {
            tag = "div",
            text = {
                tag = "lark_md",
                content = "这是一条来自 **" .. escape_md(alias) .. "** 的蜂窝连通性测试消息。\n时间：" .. os.date("%Y-%m-%d %H:%M:%S") .. "\n信号 CSQ：" .. tostring(csq),
            },
        },
    }
    return feishu.send_card("🧪 连通性测试 · " .. alias, "indigo", elements)
end

return feishu
