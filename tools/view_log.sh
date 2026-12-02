#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CLI="$ROOT_DIR/tools/bin/luatos-cli"
LOCATION="${TARGET_LOCATION:-}"

if [[ "${1:-}" == "--location" && -n "${2:-}" ]]; then
  LOCATION="$2"
fi

LOC_ARGS=()
if [[ -n "$LOCATION" ]]; then
  LOC_ARGS=(--location "$LOCATION")
fi

RESOLVED_LOC="$(python3 "$ROOT_DIR/tools/find_target_port.py" "${LOC_ARGS[@]}" --role location)"
CMD_PORT="$(python3 "$ROOT_DIR/tools/find_target_port.py" --location "$RESOLVED_LOC" --role cmd)"

echo "监听目标开发板 ($RESOLVED_LOC) 实时日志: $CMD_PORT (Ctrl+C 退出)"
exec "$CLI" log view-binary --port "$CMD_PORT" --baud 921600 --probe
