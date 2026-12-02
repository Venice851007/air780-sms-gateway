# Changelog

All notable changes to **air780-sms-gateway** will be documented in this file.

## [v1.0.0] - 2026-12-02

### Added
- **纯片上独立运行架构**：基于合宙 `Air780EPM (EC718PM)` + `LuatOS`，无需电脑驱动或上位机常驻，插入任意 5V 电源即可通过 4G 蜂窝网络独立运行。
- **全量短信转发与长短信合并**：支持 `sms.setNewSmsCb` + `SMS_INC` 双监听、`sms.autoLong(true)` 长短信自动拼接与 2 秒重复投递去重。
- **飞书自定义机器人卡片与加签**：片上实现 `HMAC-SHA256 + Base64` 安全签名校验、交互式卡片渲染，以及 4~8 位数字验证码自动识别高亮。
- **开机通知与每日心跳**：冷启动入网自动推送上线卡片（含型号、IMEI、ICCID、CSQ/RSRP、蜂窝 IP）；每日定时（默认北京时间 `09:00`）上报运行时长、收发统计与内存余量。
- **掉电/断网持久化队列**：基于片上 `fskv` 存储最多 50 条待发短信，配合指数退避重试（5s → 300s），断网或重启恢复后自动补发。
- **高可靠自愈机制**：9 秒硬件看门狗、多路 SNTP 校时、连续断网 3 分钟飞行模式复位射频、连续断网 10 分钟软重启自愈。
- **USB 虚拟串口免重烧运维**：支持 `STATUS`、`SMS_INFO`、`TEST`、`HEARTBEAT`、`SEND_SMS`、`SET_WEBHOOK`、`SET_SECRET`、`SET_ALIAS`、`CLEAR_QUEUE`、`REBOOT` 指令。
- **macOS 原生命令行烧录与日志工具链**：配套单板自动发现 / 多板 Location ID 锁定脚本，防止多板环境误刷。

### Verified Hardware Matrix
- **模组**：合宙 `Air780EPM`（芯片 `EC718PM`，硬件版本 `Air780EPM_A12`）
- **固件**：`LuatOS-SoC_V2044_Air780EPM_1.soc`（1 号固件，内置 `sms` / `http` / `crypto` / `fskv` / `wdt`）
- **SIM 卡**：中国移动 5G 普通手机卡（4G 蜂窝数据 + 正常短信通道）
- **已验证场景**：`10086` 真实中文超长回执短信、本机验证码高亮卡片、拔插独立 5V 电源冷启动上线与持久化计数。
