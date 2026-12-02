-- air780-sms-gateway 配置模板（供分享/版本控制使用，无真实密钥）
local config = {
    project_name = "air780-sms-gateway",
    project_version = "1.0.0",
    device_alias = "Air780EPM-SIM1",

    feishu_webhook = "https://open.feishu.cn/open-apis/bot/v2/hook/YOUR_WEBHOOK_TOKEN",
    feishu_secret = "YOUR_SIGN_SECRET",

    enable_boot_notify = true,
    enable_daily_heartbeat = true,
    heartbeat_hour = 9,
    heartbeat_minute = 0,
    enable_otp_highlight = true,

    http_timeout_ms = 15000,
    max_queue_size = 50,
    retry_base_sec = 5,
    retry_max_sec = 300,
    net_offline_flymode_sec = 180,
    net_offline_reboot_sec = 600,
    http_fail_flymode_count = 6,

    ntp_servers = {
        "ntp.aliyun.com",
        "ntp.tencent.com",
        "cn.ntp.org.cn",
    },

    enable_wdt = true,
    wdt_timeout_ms = 9000,
    wdt_feed_ms = 3000,
    led_pin = 27,
    enable_usb_cli = true,
}

return config
