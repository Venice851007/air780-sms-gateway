#!/usr/bin/env python3
"""
在 macOS 上自动发现或按 USB Location ID 精准定位 Air780EPM (AirM2M Compo) 的串口节点。
- 当主机仅连接 1 块开发板时，自动选中；
- 当主机同时连接多块开发板时，列出所有设备的 Location ID 并要求显式指定，防止误刷。

用法:
  python3 tools/find_target_port.py [--location 0xXXXXXXXX] [--role cmd|diag|vuart|location|json]
"""
import argparse
import json
import os
import re
import subprocess
import sys


def parse_airm2m_devices():
    out = subprocess.check_output(
        ["ioreg", "-r", "-n", "AirM2M Compo", "-l", "-w", "0"],
        text=True,
        errors="replace",
    )
    devices = []
    blocks = re.split(r"(?=\+-o AirM2M Compo@)", out)
    for blk in blocks:
        if "AirM2M Compo@" not in blk:
            continue
        m_loc = re.search(r'"locationID"\s*=\s*(\d+)', blk)
        m_addr = re.search(r'"USB Address"\s*=\s*(\d+)', blk)
        m_sess = re.search(r'"sessionID"\s*=\s*(\d+)', blk)
        if not m_loc:
            continue
        loc_int = int(m_loc.group(1))
        loc_hex = f"0x{loc_int:08x}"

        # 解析每个 USB 接口号 -> IOCalloutDevice
        # IF3 = com@2 (SOC log + AT/Boot cmd)
        # IF5 = log@4 (CP binary diag)
        # IF7 = com@6 (USB VUART_0)
        ports = {}
        if_chunks = re.split(r"(?=\+-o IOUSBHostInterface@)", blk)
        for ch in if_chunks[1:]:
            m_if = re.search(r'"bInterfaceNumber"\s*=\s*(\d+)', ch)
            m_dev = re.search(r'"IOCalloutDevice"\s*=\s*"([^"]+)"', ch)
            if m_if and m_dev:
                if_num = int(m_if.group(1))
                dev_path = m_dev.group(1)
                if if_num == 3:
                    ports["cmd"] = dev_path
                elif if_num == 5:
                    ports["diag"] = dev_path
                elif if_num == 7:
                    ports["vuart"] = dev_path

        devices.append(
            {
                "location": loc_hex,
                "address": int(m_addr.group(1)) if m_addr else None,
                "session_id": int(m_sess.group(1)) if m_sess else None,
                "ports": ports,
            }
        )
    return devices


def normalize_loc(loc):
    loc = loc.strip().lower()
    if not loc:
        return None
    if not loc.startswith("0x"):
        return f"0x{int(loc):08x}"
    return loc


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--location",
        default=os.environ.get("TARGET_LOCATION", ""),
        help="目标开发板 USB Location ID（单板接入时可省略；多板接入时必填）",
    )
    parser.add_argument(
        "--role",
        choices=["cmd", "diag", "vuart", "location", "json"],
        default="json",
    )
    args = parser.parse_args()

    target_loc = normalize_loc(args.location)
    devices = parse_airm2m_devices()

    if target_loc:
        matched = [d for d in devices if d["location"] == target_loc]
    else:
        matched = devices

    if args.role == "json":
        print(
            json.dumps(
                {"target": target_loc or "auto", "matched": matched, "all": devices},
                indent=2,
                ensure_ascii=False,
            )
        )
        sys.exit(0 if matched else 1)

    if not matched:
        if target_loc:
            print(f"ERROR: 未找到 Location ID 为 {target_loc} 的 Air780EPM 开发板", file=sys.stderr)
        else:
            print("ERROR: 未检测到任何 AirM2M Compo (Air780EPM) 开发板，请检查 USB 数据线连接", file=sys.stderr)
        sys.exit(1)

    if len(matched) > 1:
        print("ERROR: 检测到多块 AirM2M 开发板，为防误刷请显式指定 --location 或环境变量 TARGET_LOCATION：", file=sys.stderr)
        for d in matched:
            print(f"  - location={d['location']}  cmd={d['ports'].get('cmd')}  vuart={d['ports'].get('vuart')}", file=sys.stderr)
        sys.exit(2)

    dev = matched[0]
    if args.role == "location":
        print(dev["location"])
        return

    port = dev["ports"].get(args.role)
    if not port:
        print(f"ERROR: 开发板 {dev['location']} 缺少 {args.role} 串口", file=sys.stderr)
        sys.exit(1)

    print(port)


if __name__ == "__main__":
    main()
