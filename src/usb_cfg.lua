-- 可选 USB 虚拟串口管理命令（115200 8N1），方便插电脑时免重烧修改配置或触发测试
local config = require("config")
local store = require("store")
local feishu = require("feishu")
local net_guard = require("net_guard")

local usb_cfg = {}

local function write_line(uart_id, text)
    pcall(uart.write, uart_id, tostring(text) .. "\r\n")
end

local function handle_command(uart_id, line)
    line = line:gsub("^%s+", ""):gsub("%s+$", "")
    if #line == 0 then
        return
    end

    local cmd, arg = line:match("^(%S+)%s*(.*)$")
    cmd = (cmd or ""):upper()

    if cmd == "HELP" then
        write_line(uart_id, "Commands: STATUS | SMS_INFO | SEND_SMS <phone|SELF> <msg> | TEST | HEARTBEAT | SET_WEBHOOK <url> | SET_SECRET <secret> | SET_ALIAS <name> | CLEAR_QUEUE | REBOOT")
    elseif cmd == "SMS_INFO" then
        local phone = (mobile and mobile.number and mobile.number()) or ""
        local imsi = (mobile and mobile.imsi and mobile.imsi()) or ""
        local iccid = (mobile and mobile.iccid and mobile.iccid()) or ""
        local st = (mobile and mobile.status and mobile.status()) or -1
        local csq = (mobile and mobile.csq and mobile.csq()) or 0
        write_line(uart_id, string.format(
            "OK phone=%s imsi=%s iccid=%s status=%s csq=%s sms_lib=%s",
            tostring(phone),
            tostring(imsi),
            tostring(iccid),
            tostring(st),
            tostring(csq),
            tostring(sms ~= nil)
        ))
    elseif cmd == "SEND_SMS" then
        local target, msg = arg:match("^(%S+)%s+(.+)$")
        if not target or not msg then
            write_line(uart_id, "ERR usage: SEND_SMS <phone|SELF> <msg>")
            return
        end
        if target:upper() == "SELF" then
            local self_num = (mobile and mobile.number and mobile.number()) or ""
            if type(self_num) ~= "string" or #self_num < 5 then
                write_line(uart_id, "ERR sim_number_empty")
                return
            end
            target = self_num
        end
        if not sms or not sms.send then
            write_line(uart_id, "ERR sms_lib_unavailable")
            return
        end
        write_line(uart_id, "Sending SMS to " .. target .. " ...")
        sys.taskInit(function()
            local send_fn = sms.sendLong or sms.send
            local ok, ret = pcall(send_fn, target, msg)
            if ok and ret then
                write_line(uart_id, "OK sms sent to " .. target)
            else
                write_line(uart_id, "ERR sms_send_failed " .. tostring(ret))
            end
        end)
    elseif cmd == "STATUS" then
        local stats = store.get_stats()
        local imei = (mobile and mobile.imei and mobile.imei()) or "?"
        local iccid = (mobile and mobile.iccid and mobile.iccid()) or "?"
        local csq = (mobile and mobile.csq and mobile.csq()) or 0
        local ip = (socket and socket.localIP and socket.localIP()) or "?"
        write_line(uart_id, string.format(
            "OK alias=%s imei=%s iccid=%s csq=%s ip=%s ready=%s time=%s uptime=%ds rx=%d tx=%d fail=%d pending=%d",
            store.get_alias(),
            tostring(imei),
            tostring(iccid),
            tostring(csq),
            tostring(ip),
            tostring(net_guard.is_ready()),
            os.date("%Y-%m-%d %H:%M:%S"),
            net_guard.get_uptime_sec(),
            stats.rx,
            stats.tx,
            stats.fail,
            stats.pending
        ))
    elseif cmd == "TEST" then
        write_line(uart_id, "Sending test card to Feishu...")
        sys.taskInit(function()
            local ok, err = feishu.send_test()
            write_line(uart_id, ok and "OK test sent" or ("ERR " .. tostring(err)))
        end)
    elseif cmd == "HEARTBEAT" then
        write_line(uart_id, "Sending heartbeat card to Feishu...")
        sys.taskInit(function()
            local ok, err = feishu.send_heartbeat(net_guard.get_uptime_sec())
            write_line(uart_id, ok and "OK heartbeat sent" or ("ERR " .. tostring(err)))
        end)
    elseif cmd == "SET_WEBHOOK" and #arg > 10 then
        store.set_webhook(arg)
        write_line(uart_id, "OK webhook updated")
    elseif cmd == "SET_SECRET" then
        store.set_secret(arg)
        write_line(uart_id, "OK secret updated")
    elseif cmd == "SET_ALIAS" and #arg > 0 then
        store.set_alias(arg)
        write_line(uart_id, "OK alias updated: " .. arg)
    elseif cmd == "CLEAR_QUEUE" then
        store.clear_queue()
        write_line(uart_id, "OK sms queue cleared")
    elseif cmd == "REBOOT" then
        write_line(uart_id, "OK rebooting...")
        sys.timerStart(function()
            if rtos and rtos.reboot then rtos.reboot() end
        end, 500)
    else
        write_line(uart_id, "ERR unknown command, send HELP")
    end
end

function usb_cfg.init()
    if not config.enable_usb_cli or not uart or not uart.VUART_0 then
        return
    end

    local uid = uart.VUART_0
    local ok = pcall(uart.setup, uid, 115200, 8, 1)
    if not ok then
        log.warn("usb_cfg", "VUART_0 setup failed")
        return
    end

    local rx_buf = ""
    uart.on(uid, "receive", function(id, len)
        local data = uart.read(id, len or 512)
        if not data or #data == 0 then
            return
        end
        rx_buf = rx_buf .. data
        if #rx_buf > 2048 then
            rx_buf = rx_buf:sub(-1024)
        end
        while true do
            local pos = rx_buf:find("[\r\n]")
            if not pos then
                break
            end
            local line = rx_buf:sub(1, pos - 1)
            rx_buf = rx_buf:sub(pos + 1)
            if #line > 0 then
                pcall(handle_command, id, line)
            end
        end
    end)

    log.info("usb_cfg", "USB virtual UART CLI ready on VUART_0")
end

return usb_cfg
