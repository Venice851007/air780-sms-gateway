-- 板载状态灯指示：搜网快闪 / 在线慢闪 / 推送异常双闪
local config = require("config")
local net_guard = require("net_guard")
local sms_handler = require("sms_handler")

local led_status = {}

function led_status.init()
    if not config.led_pin or not gpio or not gpio.setup then
        return
    end

    local ok, set_led = pcall(gpio.setup, config.led_pin, 0)
    if not ok or type(set_led) ~= "function" then
        log.warn("led", "gpio.setup failed on pin", config.led_pin)
        return
    end

    log.info("led", "status LED initialized on GPIO", config.led_pin)

    sys.taskInit(function()
        while true do
            if not net_guard.is_ready() then
                -- 搜网/断网：快闪
                set_led(1)
                sys.wait(150)
                set_led(0)
                sys.wait(150)
            elseif not sms_handler.is_healthy() then
                -- 在线但有推送失败积压：双闪告警
                set_led(1)
                sys.wait(100)
                set_led(0)
                sys.wait(120)
                set_led(1)
                sys.wait(100)
                set_led(0)
                sys.wait(1200)
            else
                -- 正常在线待机：慢闪呼吸
                set_led(1)
                sys.wait(100)
                set_led(0)
                sys.wait(2900)
            end
        end
    end)
end

return led_status
