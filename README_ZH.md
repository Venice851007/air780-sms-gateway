# air780-sms-gateway

[English](README.md) | **简体中文**

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-LuatOS%20%7C%20Air780EPM%20(EC718PM)-green.svg)](https://docs.openluat.com/air780epm/)
[![Release](https://img.shields.io/badge/Release-v1.0.0-orange.svg)](CHANGELOG.md)

基于合宙 **Air780EPM (`EC718PM`) + LuatOS** 的**独立蜂窝短信网关**（`v1.0.0` 已支持飞书自定义群机器人，后续规划支持多通道推送）。

将插有中国移动/联通 SIM 卡的开发板插在任意 **5V 手机充电头、充电宝或设备 USB 口**上，无需电脑驱动、上位机软件或云端中转服务，即可通过 4G 蜂窝网络自动将所有短信实时转发到指定通道。

---

## 核心特性

- **完全片上独立运行**：零宿主机依赖，关闭多余 USB RNDIS 网卡，插电 10~20 秒自动入网并上线。
- **全量短信转发 + 长短信自动合并**：开启底层 `sms.autoLong(true)` 自动拼接超长中文短信，内置 2 秒防重投去重。
- **飞书安全加签 + 交互卡片**：片上原生实现飞书 `HMAC-SHA256 + Base64` 签名校验；自动识别 4~8 位数字验证码并在卡片顶部高亮显示。
- **开机上线通知 + 每日心跳汇报**：通电入网自动推送设备型号、IMEI、ICCID、信号强度（CSQ/RSRP）与蜂窝 IP；每日北京时间 `09:00` 汇报连续运行时长、累计转发量与内存余量。
- **断网/掉电不丢短信**：基于片上 `fskv` 的掉电持久化 FIFO 队列（默认最多缓存 50 条）+ 指数退避重试（5s → 300s），恢复联网或重启后自动补发。
- **无人值守自愈**：9 秒硬件看门狗（`wdt`）、多路 SNTP 自动校时、连续断网 3 分钟飞行模式复位射频、连续断网 10 分钟软重启自愈。
- **USB 虚拟串口免重烧改配置**：后续更换 Webhook / Secret / 设备名无需重新烧录脚本。
- **macOS 原生烧录与日志工具链**：配套单板自动发现 / 多板 USB Location ID 防误刷锁定脚本，无需 Windows 虚拟机。

---

## 已实测硬件矩阵

| 项目 | 实测规格 |
| :--- | :--- |
| 模组 / 芯片 | 合宙 `Air780EPM`（`EC718PM` / `Air780EPM_A12`） |
| 底层固件 | **`LuatOS-SoC_V2044_Air780EPM_1.soc`（1 号固件）** |
| SIM 卡 | 中国移动 5G 普通手机卡（4G Cat.1 数据 + 短信） |
| 实测场景 | `10086` 超长中文回执短信、验证码高亮卡片、拔插纯 5V 充电头独立运行 |

> **避坑必看**：
> 1. **必须使用内置 `sms` 核心库的 1 号固件**（如 `LuatOS-SoC_V2044_Air780EPM_1.soc`）。出厂或部分精简编号固件（例如 8 号固件）未编入 `sms` 库，会导致 `sms` 模块为 `nil`、无法收发短信。
> 2. **运营商限制**：`Air780EPM` 原生支持**中国移动**与**中国联通**普通手机卡短信（5G 卡向下兼容 4G）；不支持中国电信卡短信，纯流量物联卡通常也关闭了短信通道。

---

## 目录结构

```text
├── src/                        # 烧录进 Air780EPM 的 LuatOS 脚本
│   ├── main.lua                # 入口：看门狗、开机通知、每日心跳
│   ├── config.lua              # 本地配置文件（已 gitignore，由 config.example.lua 复制生成）
│   ├── store.lua               # fskv 持久化配置与断网短信队列
│   ├── feishu.lua              # 飞书签名校验、交互卡片与 HTTPS 推送
│   ├── sms_handler.lua         # 短信监听、长短信拼接与重试消费协程
│   ├── net_guard.lua           # 蜂窝网络守护、SNTP 校时与自愈
│   ├── led_status.lua          # 板载状态灯控制（GPIO27）
│   └── usb_cfg.lua             # USB 虚拟串口免重烧运维命令
├── config.example.lua          # 配置模板
├── firmware/                   # 放置官方 Air780EPM 1 号 .soc 固件
├── tools/                      # macOS 命令行烧录、日志解码与串口运维脚本
│   ├── find_target_port.py     # 单板自动发现 / 多板按 USB Location ID 锁定
│   ├── flash.sh                # 一键烧录脚本区（或 --full 全量烧录）
│   ├── view_log.sh             # 实时解码查看 LuatOS 日志
│   └── board_cli.py            # 通过 USB 虚拟串口发送运维指令
├── CHANGELOG.md
├── LICENSE
├── README.md                   # 英文文档
└── README_ZH.md                # 简体中文文档
```

---

## 快速开始

### 1. 创建飞书自定义机器人并生成配置

1. 在目标飞书群中依次点击 **设置 → 群机器人 → 添加机器人 → 自定义机器人**。
2. 勾选 **签名校验**，复制得到的 **Webhook 地址** 与 **签名密钥（Secret）**。
3. 在项目根目录复制配置模板并填入真实配置：
   ```bash
   cp config.example.lua src/config.lua
   ```
   编辑 `src/config.lua`，填入 `feishu_webhook`、`feishu_secret` 与自定义 `device_alias`（`src/config.lua` 已加入 `.gitignore`，不会提交到 Git）。

### 2. 烧录到开发板

#### 方式 A：Windows（使用合宙官方 LuaTools，最简单）

1. 前往 [合宙资料中心](https://docs.openluat.com/air780epm/luatos/firmware/) 下载 **LuaTools** 与 **Air780EPM 1 号固件**（`LuatOS-SoC_Vxxxx_Air780EPM_1.soc`）。
2. 打开 LuaTools → 项目管理测试 → 选择下载好的 **1 号 `.soc` 固件**，并添加本项目 `src/` 目录下的全部 `.lua` 文件。
3. 使用数据线连接开发板，点击 **下载底层和脚本** 即可完成烧录。

#### 方式 B：macOS（纯原生命令行，无需虚拟机）

1. 准备 Rust 工具链（`brew install rust git-lfs`），克隆并编译开源工具 `wendal/luatos-cli`：
   ```bash
   git clone --depth 1 https://github.com/wendal/luatos-cli.git tools/luatos-cli
   # 重要：拉取真实的 EC718M USB AgentBoot 二进制（避免仅下到 130B 的 Git LFS 指针文件）
   git -C tools/luatos-cli lfs pull --include="refs/origin_tools/ec_download/agentboot/*"
   git -C tools/luatos-cli lfs checkout refs/origin_tools/ec_download/agentboot/ec718m_usb.bin

   cargo build --manifest-path tools/luatos-cli/Cargo.toml --release -p luatos-cli
   mkdir -p tools/bin
   cp tools/luatos-cli/target/release/luatos-cli tools/bin/luatos-cli
   ```
2. 下载 Air780EPM 1 号固件到 `firmware/` 目录（参考 [firmware/README.md](firmware/README.md)）：
   ```bash
   ./tools/bin/luatos-cli resource download Air780EPM V2044 --output firmware
   # 仅保留 LuatOS-SoC_V2044_Air780EPM_1.soc 在 firmware/ 根目录
   ```
3. 执行烧录（首次部署或更换底层固件用 `--full`，日常改 Lua 代码直接执行 `./tools/flash.sh` 即可）：
   ```bash
   ./tools/flash.sh --full
   ```
   > 若主机同时连接了多块合宙开发板，脚本会自动拒绝盲刷并列出所有设备的 Location ID，此时按提示通过 `--location 0xXXXXXXXX` 或环境变量 `TARGET_LOCATION=0xXXXXXXXX` 指定目标板即可。

---

## 运维与调试

### 查看实时解码日志（macOS）
```bash
./tools/view_log.sh
```

### USB 虚拟串口运维命令（`115200 8N1`，换群免重烧）
插上电脑后，可通过任意串口助手或自带脚本向 `VUART_0` 发送命令：
```bash
python3 tools/board_cli.py STATUS                 # 查看信号、IP、时间与收发计数
python3 tools/board_cli.py SMS_INFO               # 查看本机号、IMSI、ICCID 与 sms 库状态
python3 tools/board_cli.py TEST                   # 发送一条连通性测试卡片到飞书
python3 tools/board_cli.py HEARTBEAT              # 立即触发一次心跳卡片
python3 tools/board_cli.py SEND_SMS 10086 CXLL    # 发送 10086 免费流量查询触发真实长短信测试
python3 tools/board_cli.py SET_WEBHOOK <新URL>    # 持久化更新 Webhook（掉电不丢）
python3 tools/board_cli.py SET_SECRET <新Secret>  # 持久化更新签名密钥
python3 tools/board_cli.py SET_ALIAS <新设备名>   # 持久化更新设备别名
python3 tools/board_cli.py CLEAR_QUEUE            # 清空待补发队列
python3 tools/board_cli.py REBOOT                 # 软重启开发板
```

### 状态灯含义（`GPIO27`）

| 闪烁节奏 | 状态含义 |
| :--- | :--- |
| 快闪（亮 150ms / 灭 150ms） | 正在搜网或蜂窝离线 |
| 慢闪（亮 100ms / 灭 2900ms） | 蜂窝在线，运行正常 |
| 双闪告警（闪两下停 1.2s） | 有短信推送失败，正在退避重试 |

---

## 独立供电部署建议

- 推荐使用 **5V / 1A 及以上** 稳定电源（普通手机充电头、路由器/工控机足额供电 USB 口，或支持小电流不断电模式的充电宝）。
- 4G 射频在搜网与发送 HTTPS 请求瞬间存在脉冲电流，避免使用过长过细的劣质线材或无源 USB 分线器，否则可能导致欠压反复重启。

---

## 路线图（Roadmap）

- [x] `v1.0.0`：Air780EPM 独立蜂窝短信网关（飞书加签卡片、验证码高亮、掉电持久化队列、每日心跳与 macOS 命令行工具链）。
- [ ] 可插拔多通道推送架构（`src/channels/`）：支持企业微信、钉钉、Telegram Bot、Bark 与通用自定义 Webhook。
- [ ] 来电未接提醒通知。
- [ ] 白名单短信远程指令（状态查询、重启、代发短信）。

---

## 开源协议

基于 [MIT License](LICENSE) 开源。
