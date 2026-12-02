#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CLI="$ROOT_DIR/tools/bin/luatos-cli"
LOCATION="${TARGET_LOCATION:-}"
MODE="script"
SOC_FILE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --full)
      MODE="full"
      shift
      ;;
    --soc)
      SOC_FILE="$2"
      shift 2
      ;;
    --location)
      LOCATION="$2"
      shift 2
      ;;
    -h|--help)
      echo "用法: $0 [--full] [--soc firmware/xxx.soc] [--location 0xXXXXXXXX]"
      echo "  --full      全量烧录底层 .soc 固件与脚本（首次部署或更换底层固件时使用）"
      echo "  --soc       手动指定 .soc 固件路径（默认自动选用 firmware/ 下最新 .soc）"
      echo "  --location  当主机连接多块开发板时，按 USB Location ID 锁定目标板"
      exit 0
      ;;
    *)
      echo "未知参数: $1（执行 $0 --help 查看用法）"
      exit 1
      ;;
  esac
done

if [[ ! -f "$ROOT_DIR/src/config.lua" ]]; then
  echo "ERROR: 缺少 src/config.lua，请先复制模板并填入你的飞书 Webhook 与签名密钥："
  echo "  cp config.example.lua src/config.lua"
  exit 1
fi

if [[ ! -x "$CLI" ]]; then
  echo "ERROR: 未找到可执行文件 $CLI，请按 README.md 说明编译安装 luatos-cli"
  exit 1
fi

if [[ -z "$SOC_FILE" ]]; then
  SOC_FILE="$(find "$ROOT_DIR/firmware" -maxdepth 1 -name '*.soc' ! -name '._*' | sort | tail -n 1)"
fi

if [[ -z "$SOC_FILE" || ! -f "$SOC_FILE" ]]; then
  echo "ERROR: firmware/ 目录下未找到 .soc 固件文件（请先下载 Air780EPM 1 号固件）"
  exit 1
fi

LOC_ARGS=()
if [[ -n "$LOCATION" ]]; then
  LOC_ARGS=(--location "$LOCATION")
fi

RESOLVED_LOC="$(python3 "$ROOT_DIR/tools/find_target_port.py" "${LOC_ARGS[@]}" --role location)"
CMD_PORT="$(python3 "$ROOT_DIR/tools/find_target_port.py" --location "$RESOLVED_LOC" --role cmd)"

echo "目标开发板 Location: $RESOLVED_LOC"
echo "目标命令/日志串口:   $CMD_PORT"
echo "使用 SOC 固件:       $SOC_FILE"

# 复制干净的 Lua 源码到 /tmp 目录，避开外置盘可能产生的 macOS ._* 元文件
STAGE_DIR="/tmp/air780epm_sms_stage"
rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR"
for f in "$ROOT_DIR/src"/*.lua; do
  base="$(basename "$f")"
  [[ "$base" == ._* ]] && continue
  cp "$f" "$STAGE_DIR/$base"
done

echo "已打包脚本清单:"
ls -la "$STAGE_DIR"

if [[ "$MODE" == "full" ]]; then
  echo ">>> 开始全量烧录（底层固件 + 脚本）..."
  "$CLI" flash run --soc "$SOC_FILE" --port "$CMD_PORT" --script "$STAGE_DIR"
else
  echo ">>> 开始仅烧录脚本区..."
  "$CLI" flash script --soc "$SOC_FILE" --port "$CMD_PORT" --script "$STAGE_DIR"
fi

echo ">>> 烧录完成，等待目标板 ($RESOLVED_LOC) 重新枚举串口..."
NEW_CMD_PORT=""
for _ in $(seq 1 15); do
  sleep 1
  if NEW_CMD_PORT="$(python3 "$ROOT_DIR/tools/find_target_port.py" --location "$RESOLVED_LOC" --role cmd 2>/dev/null)"; then
    break
  fi
done
if [[ -n "$NEW_CMD_PORT" ]]; then
  echo ">>> 目标板已上线，日志串口: $NEW_CMD_PORT"
  echo ">>> 可执行 ./tools/view_log.sh 查看实时日志"
else
  echo "WARN: 等待 15 秒未检测到目标板重新枚举，请检查 USB 连接"
fi
