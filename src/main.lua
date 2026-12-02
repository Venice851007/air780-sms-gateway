-- air780-sms-gateway: Standalone Cellular SMS Gateway for Air780EPM (EC718PM) + LuatOS
-- 插电即用，不依赖宿主机，内置全量短信转发、长短信合并、开机通知、每日心跳与断网补发

PROJECT = "air780-sms-gateway"
VERSION = "1.0.0"

sys = require("sys")
require("sysplus")

local config = require("config")
local store = require("store")
local feishu = require("feishu")
local net_guard = require("net_guard")
local sms_handler = require("sms_handler")
local led_status = require("led_status")
local usb_cfg = require("usb_cfg")

-- 1. 硬件看门狗（防死锁）
if config.enable_wdt and wdt then
    pcall(wdt.init, config.wdt_timeout_ms)
    sys.timerLoopStart(function()
        pcall(wdt.feed)
    end, config.wdt_feed_ms)
    log.info("main", "hardware WDT enabled")
end

-- 2. 关闭默认不需要的 USB RNDIS（避免插到其他电脑时弹出虚拟网卡）
if mobile and mobile.config and mobile.CONF_USB_ETHERNET then
    pcall(mobile.config, mobile.CONF_USB_ETHERNET, 0)
end

-- 3. 初始化各核心模块
store.init()
net_guard.init()
sms_handler.init()
led_status.init()
usb_cfg.init()

log.info("main", "========================================")
log.info("main", PROJECT, "v" .. VERSION, "booting...")
log.info("main", "libs check: sms=", sms ~= nil, "http=", http ~= nil, "crypto=", crypto ~= nil, "fskv=", fskv ~= nil)
log.info("main", "========================================")

-- 4. 开机上线通知协程
if config.enable_boot_notify then
    sys.taskInit(function()
        -- 等待网络就绪
        while not net_guard.is_ready() do
            sys.waitUntil("NET_ONLINE", 5000)
        end

        -- 等待时间校准（最多 20 秒）
        local wait_t = 0
        while not net_guard.is_time_valid() and wait_t < 20 do
            net_guard.sync_time()
            sys.waitUntil("TIME_READY", 4000)
            wait_t = wait_t + 4
        end

        -- 最多尝试 5 次发送上线卡片
        for attempt = 1, 5 do
            local ok, err = feishu.send_boot_notice(net_guard.get_uptime_sec())
            if ok then
                log.info("main", "boot notice sent successfully")
                break
            end
            log.warn("main", "boot notice attempt", attempt, "failed:", err)
            sys.wait(attempt * 5000)
        end
    end)
end

-- 5. 每日定时心跳汇报协程
if config.enable_daily_heartbeat then
    sys.taskInit(function()
        -- 开机先等 60 秒，避免与开机通知抢占带宽
        sys.wait(60000)

        while true do
            if net_guard.is_ready() and net_guard.is_time_valid() then
                local now = os.date("*t")
                local today = string.format("%04d-%02d-%02d", now.year, now.month, now.day)
                local hb_hour, hb_min = store.get_heartbeat_time()

                local reached = (now.hour > hb_hour) or (now.hour == hb_hour and now.min >= hb_min)
                if reached and store.get_last_heartbeat_day() ~= today then
                    log.info("main", "sending daily heartbeat for", today)
                    local ok, err = feishu.send_heartbeat(net_guard.get_uptime_sec())
                    if ok then
                        store.set_last_heartbeat_day(today)
                        log.info("main", "daily heartbeat sent ok")
                    else
                        log.warn("main", "daily heartbeat failed:", err)
                    end
                end
            end
            sys.wait(60000)
        end
    end)
end

-- 启动 LuatOS 主事件循环
sys.run()
