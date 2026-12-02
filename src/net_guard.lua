-- 蜂窝网络守护、SNTP 自动校时、断网/假死自愈
local config = require("config")

local net_guard = {}

local ip_ready = false
local time_synced = false
local offline_sec = 0
local http_fail_streak = 0
local flymode_recovering = false
local boot_tick_sec = 0

local function do_reboot(reason)
    log.warn("net_guard", "rebooting device:", reason)
    sys.wait(500)
    if rtos and rtos.reboot then
        rtos.reboot()
    elseif pm and pm.reboot then
        pm.reboot()
    end
end

local function is_valid_unix_time()
    -- 2024-01-01 00:00:00 UTC = 1704067200
    return (os.time() or 0) > 1704067200
end

function net_guard.is_ready()
    return ip_ready
end

function net_guard.is_time_valid()
    return time_synced or is_valid_unix_time()
end

function net_guard.get_uptime_sec()
    return boot_tick_sec
end

function net_guard.sync_time()
    if socket and socket.sntp then
        log.info("net_guard", "triggering SNTP sync")
        pcall(socket.sntp, config.ntp_servers)
    end
end

function net_guard.recover_rf(reason)
    if flymode_recovering then
        return
    end
    flymode_recovering = true
    sys.taskInit(function()
        log.warn("net_guard", "RF recovery via flymode:", reason)
        if mobile and mobile.flymode then
            pcall(mobile.flymode, 0, true)
            sys.wait(3000)
            pcall(mobile.flymode, 0, false)
        end
        sys.wait(5000)
        flymode_recovering = false
    end)
end

function net_guard.report_http_result(ok)
    if ok then
        http_fail_streak = 0
        return
    end
    http_fail_streak = http_fail_streak + 1
    log.warn("net_guard", "http fail streak:", http_fail_streak)
    if http_fail_streak >= config.http_fail_flymode_count then
        http_fail_streak = 0
        net_guard.recover_rf("http_fail_streak")
    end
end

function net_guard.init()
    -- 启用移芯协议栈自动网络检测与异常恢复
    if mobile and mobile.setAuto then
        pcall(mobile.setAuto, 10000, 30000, 5, true, 60000)
    end

    -- 确保 SIM 卡与射频处于正常工作模式（退出飞行模式）
    if mobile and mobile.flymode then
        pcall(mobile.flymode, 0, false)
    end

    sys.subscribe("IP_READY", function(ip, adapter)
        ip_ready = true
        offline_sec = 0
        log.info("net_guard", "IP_READY:", ip, "adapter:", adapter)
        net_guard.sync_time()
        sys.publish("NET_ONLINE")
    end)

    sys.subscribe("IP_LOSE", function(adapter)
        ip_ready = false
        log.warn("net_guard", "IP_LOSE adapter:", adapter)
        sys.publish("NET_OFFLINE")
    end)

    sys.subscribe("NTP_UPDATE", function()
        time_synced = true
        log.info("net_guard", "NTP synced:", os.date("%Y-%m-%d %H:%M:%S"))
        sys.publish("TIME_READY")
    end)

    sys.subscribe("NTP_ERROR", function()
        log.warn("net_guard", "NTP sync error")
    end)

    -- 主守护协程：每秒计时，负责周期校时与长期断网自愈
    sys.taskInit(function()
        local last_sntp_sec = 0
        local did_flymode_this_outage = false

        while true do
            sys.wait(1000)
            boot_tick_sec = boot_tick_sec + 1

            -- 兜底检查（防止 IP_READY 事件在订阅前已触发）
            if not ip_ready and socket and socket.localIP then
                local ok, ip = pcall(socket.localIP)
                if ok and type(ip) == "string" and ip ~= "" and ip ~= "0.0.0.0" then
                    ip_ready = true
                    offline_sec = 0
                    log.info("net_guard", "detected active IP:", ip)
                    net_guard.sync_time()
                    sys.publish("NET_ONLINE")
                end
            end

            if ip_ready then
                offline_sec = 0
                did_flymode_this_outage = false

                -- 首次尚未校时或每 6 小时重同步一次 NTP
                if (not time_synced and boot_tick_sec - last_sntp_sec >= 30)
                    or (boot_tick_sec - last_sntp_sec >= 21600)
                then
                    last_sntp_sec = boot_tick_sec
                    net_guard.sync_time()
                end
            else
                offline_sec = offline_sec + 1
                if offline_sec >= config.net_offline_flymode_sec and not did_flymode_this_outage then
                    did_flymode_this_outage = true
                    net_guard.recover_rf("offline_timeout")
                elseif offline_sec >= config.net_offline_reboot_sec then
                    do_reboot("offline_too_long")
                end
            end
        end
    end)
end

return net_guard
