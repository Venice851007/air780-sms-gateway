# 固件目录说明

请将合宙官方 **Air780EPM 1 号固件**（内置 `sms` 核心库）放入本目录，例如：

```text
firmware/LuatOS-SoC_V2044_Air780EPM_1.soc
```

> **重要提示**：请务必选择含 `sms` 核心库的 **1 号固件**；部分精简编号固件（如 8 号固件）未编入 `sms` 库，会导致无法收发短信。

### 获取方式

- **方式 A（macOS / Linux 命令行）**：
  ```bash
  ./tools/bin/luatos-cli resource download Air780EPM V2044 --output firmware
  ```
- **方式 B（合宙官方资料中心 / Windows LuaTools）**：
  前往 [合宙 Air780EPM 固件发布页](https://docs.openluat.com/air780epm/luatos/firmware/) 下载最新版 `LuatOS-SoC_Vxxxx_Air780EPM_1.soc`。
