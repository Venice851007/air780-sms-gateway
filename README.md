# air780-sms-gateway

**English** | [简体中文](README_ZH.md)

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-LuatOS%20%7C%20Air780EPM%20(EC718PM)-green.svg)](https://docs.openluat.com/air780epm/)
[![Release](https://img.shields.io/badge/Release-v1.0.0-orange.svg)](CHANGELOG.md)

A **standalone, plug-and-play cellular SMS gateway** built on **OpenLuat Air780EPM (`EC718PM`) + LuatOS**.

Plug the board (with an active cellular SIM card) into any **5V USB power adapter, power bank, or router USB port** — no host computer, drivers, or cloud relay required. It automatically connects over 4G Cat.1 and forwards all incoming SMS messages to your notification channel (starting with **Feishu / Lark Custom Bot** in `v1.0.0`, with multi-channel expansion planned).

---

## Features

- **100% Standalone On-Device Execution**: Runs entirely inside LuatOS on the module. Unnecessary USB RNDIS virtual NICs are disabled so it boots cleanly on any power source within 10–20 seconds.
- **Full SMS Forwarding & Long-SMS Concatenation**: Automatically merges multi-part long SMS messages (`sms.autoLong(true)`) with 2-second duplicate delivery suppression.
- **Feishu / Lark Signed Interactive Cards**: Computes `HMAC-SHA256 + Base64` request signatures locally on the module, formats clean interactive cards, and automatically extracts & highlights 4–8 digit OTP verification codes.
- **Boot Notification & Daily Heartbeat**: Reports device model, IMEI, ICCID, signal strength (`CSQ`/`RSRP`), and cellular IP on power-up; sends a daily health summary (default `09:00` UTC+8) with uptime, forwarded counters, and memory usage.
- **Power-Loss & Offline Persistence**: Incoming SMS messages are persisted into an on-chip `fskv` FIFO queue (up to 50 messages) with exponential backoff retries (`5s` → `300s`), preventing message loss during signal drops or reboots.
- **Unattended Self-Healing**: 9-second hardware watchdog (`wdt`), multi-server SNTP time sync, RF reset via airplane mode after 3 minutes offline, and automatic soft reboot after 10 minutes offline.
- **USB Virtual Serial CLI (No Reflash to Change Config)**: Update webhook URL, signing secret, or device alias over `VUART_0` (`115200 8N1`) and persist directly to `fskv`.
- **Native macOS Flashing & Log Toolchain**: Includes auto-discovery / multi-board USB Location ID locking scripts to safely flash and monitor without a Windows VM.

---

## Verified Hardware Matrix

| Item | Verified Specification |
| :--- | :--- |
| Module / SoC | OpenLuat `Air780EPM` (`EC718PM`, hardware rev `Air780EPM_A12`) |
| Base Firmware | **`LuatOS-SoC_V2044_Air780EPM_1.soc` (Firmware #1)** |
| SIM Card | China Mobile 5G consumer SIM (4G Cat.1 data + standard SMS) |
| Verified Scenarios | Carrier `10086` multi-part Chinese SMS, OTP code highlighting, standalone 5V charger hot-plug cold boot |

> **Important Pitfalls**:
> 1. **Use Firmware #1 (with `sms` built in)**: Some stripped firmware builds (such as Firmware #8) omit the `sms` core library (`sms == nil`), which breaks SMS reception and sending. Always flash **`LuatOS-SoC_Vxxxx_Air780EPM_1.soc`**.
> 2. **Carrier Compatibility**: `Air780EPM` natively supports standard consumer SIM SMS on **China Mobile** and **China Unicom** (5G SIMs fall back seamlessly to 4G). China Telecom SMS and data-only IoT SIMs without SMS capability are not supported.

---

## Project Structure

```text
├── src/                        # LuatOS scripts flashed to Air780EPM
│   ├── main.lua                # Entrypoint: WDT, boot notice, daily heartbeat
│   ├── config.lua              # Local config (gitignored; copy from config.example.lua)
│   ├── store.lua               # fskv persistent settings & offline SMS FIFO queue
│   ├── feishu.lua              # Feishu/Lark HMAC-SHA256 signing, card builder & HTTPS POST
│   ├── sms_handler.lua         # SMS callbacks, autoLong merge & retry worker
│   ├── net_guard.lua           # Cellular monitor, SNTP time sync & RF/reboot recovery
│   ├── led_status.lua          # On-board status LED indicator (GPIO27)
│   └── usb_cfg.lua             # USB virtual UART maintenance CLI
├── config.example.lua          # Configuration template
├── firmware/                   # Place official Air780EPM Firmware #1 (.soc) here
├── tools/                      # macOS CLI flashing, log decoding & serial admin scripts
│   ├── find_target_port.py     # Auto-detect single board / lock by USB Location ID
│   ├── flash.sh                # Flash script partition (or --full for core + scripts)
│   ├── view_log.sh             # Live binary AP log decoder
│   └── board_cli.py            # Send maintenance commands over USB virtual UART
├── CHANGELOG.md
├── LICENSE
├── README.md                   # English documentation
└── README_ZH.md                # Simplified Chinese documentation
```

---

## Quick Start

### 1. Configure Your Feishu / Lark Bot

1. In your target Feishu/Lark group, go to **Settings → Bots → Add Bot → Custom Bot**.
2. Enable **Signature Verification** and copy the **Webhook URL** and **Secret**.
3. Copy the template config and fill in your credentials:
   ```bash
   cp config.example.lua src/config.lua
   ```
   Edit `src/config.lua` with your `feishu_webhook`, `feishu_secret`, and `device_alias` (`src/config.lua` is gitignored).

### 2. Flash the Board

#### Option A: Windows (Official LuaTools)

1. Download **LuaTools** and **Air780EPM Firmware #1** (`LuatOS-SoC_Vxxxx_Air780EPM_1.soc`) from [OpenLuat Docs](https://docs.openluat.com/air780epm/luatos/firmware/).
2. In LuaTools, create a project, select **Firmware #1 (`.soc`)**, and add all `.lua` files under `src/`.
3. Connect the board via a USB data cable and click **Download Core & Scripts**.

#### Option B: macOS (Native CLI, No VM Needed)

1. Install Rust & Git LFS (`brew install rust git-lfs`), then clone and build `wendal/luatos-cli`:
   ```bash
   git clone --depth 1 https://github.com/wendal/luatos-cli.git tools/luatos-cli
   # Important: fetch the real EC718M USB AgentBoot binary (avoid 130-byte LFS pointer)
   git -C tools/luatos-cli lfs pull --include="refs/origin_tools/ec_download/agentboot/*"
   git -C tools/luatos-cli lfs checkout refs/origin_tools/ec_download/agentboot/ec718m_usb.bin

   cargo build --manifest-path tools/luatos-cli/Cargo.toml --release -p luatos-cli
   mkdir -p tools/bin
   cp tools/luatos-cli/target/release/luatos-cli tools/bin/luatos-cli
   ```
2. Download Air780EPM Firmware #1 into `firmware/` (see [firmware/README.md](firmware/README.md)):
   ```bash
   ./tools/bin/luatos-cli resource download Air780EPM V2044 --output firmware
   # Keep LuatOS-SoC_V2044_Air780EPM_1.soc directly under firmware/
   ```
3. Flash core + scripts on first setup (use `./tools/flash.sh` for fast script-only updates afterwards):
   ```bash
   ./tools/flash.sh --full
   ```
   > If multiple AirM2M boards are attached to the same Mac, the script refuses blind flashing and prints each board's USB Location ID. Pass `--location 0xXXXXXXXX` or `TARGET_LOCATION=0xXXXXXXXX` to lock onto the target board.

---

## Maintenance & Debugging

### Live Decoded Logs (macOS)
```bash
./tools/view_log.sh
```

### USB Virtual Serial CLI (`115200 8N1`)
Reconfigure or test the board without reflashing:
```bash
python3 tools/board_cli.py STATUS                 # Signal, IP, time & SMS counters
python3 tools/board_cli.py SMS_INFO               # Phone number, IMSI, ICCID & sms lib check
python3 tools/board_cli.py TEST                   # Send a test card via cellular network
python3 tools/board_cli.py HEARTBEAT              # Trigger an immediate heartbeat card
python3 tools/board_cli.py SEND_SMS 10086 CXLL    # Trigger a real carrier SMS reply (China Mobile)
python3 tools/board_cli.py SET_WEBHOOK <NEW_URL>  # Persist new Webhook URL to fskv
python3 tools/board_cli.py SET_SECRET <SECRET>    # Persist new signing secret to fskv
python3 tools/board_cli.py SET_ALIAS <ALIAS>      # Persist new device alias to fskv
python3 tools/board_cli.py CLEAR_QUEUE            # Clear pending offline SMS queue
python3 tools/board_cli.py REBOOT                 # Soft reboot module
```

### Status LED Patterns (`GPIO27`)

| Pattern | Meaning |
| :--- | :--- |
| Fast blink (`150ms` on / `150ms` off) | Searching for cellular network / offline |
| Slow blink (`100ms` on / `2900ms` off) | Online & healthy |
| Double blink alert (2 flashes every `1.2s`) | Delivery failed, retrying with backoff |

---

## Standalone Power Guidelines

- Use a stable **5V / 1A (or higher)** USB power supply (standard phone charger, powered USB port, or low-current-compatible power bank).
- Cellular RF transmission draws short current spikes; avoid thin/long cables or unpowered USB hubs that may cause brownout resets.

---

## Roadmap

- [x] `v1.0.0`: Standalone Air780EPM SMS gateway with Feishu/Lark signed cards, OTP highlighting, persistent offline queue, daily heartbeat & macOS CLI toolchain.
- [ ] Pluggable multi-channel dispatcher (`src/channels/`): WeCom (企业微信), DingTalk (钉钉), Telegram Bot, Bark, and generic JSON Webhook.
- [ ] Missed call alert notifications.
- [ ] Whitelisted SMS remote commands (status query, reboot, relay SMS).

---

## License

Released under the [MIT License](LICENSE).
