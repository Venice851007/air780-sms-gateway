#!/usr/bin/env python3
"""
通过 Air780EPM 的 USB 虚拟串口 (VUART_0) 发送运维命令:
  python3 tools/board_cli.py STATUS
  python3 tools/board_cli.py SMS_INFO
  python3 tools/board_cli.py TEST
  python3 tools/board_cli.py HEARTBEAT
  python3 tools/board_cli.py SEND_SMS 10086 CXLL
  python3 tools/board_cli.py SET_WEBHOOK https://open.feishu.cn/open-apis/bot/v2/hook/...
  python3 tools/board_cli.py SET_SECRET your_secret
  python3 tools/board_cli.py SET_ALIAS MyDevice

多板连接时可通过环境变量指定目标板:
  TARGET_LOCATION=0xXXXXXXXX python3 tools/board_cli.py STATUS
"""
import os
import select
import subprocess
import sys
import termios
import time


def find_vuart_port(location=""):
    script = os.path.join(os.path.dirname(__file__), "find_target_port.py")
    cmd = ["python3", script, "--role", "vuart"]
    if location:
        cmd.extend(["--location", location])
    return subprocess.check_output(cmd, text=True).strip()


def configure(fd):
    attrs = termios.tcgetattr(fd)
    attrs[0] &= ~(
        termios.IGNBRK
        | termios.BRKINT
        | termios.PARMRK
        | termios.ISTRIP
        | termios.INLCR
        | termios.IGNCR
        | termios.ICRNL
        | termios.IXON
    )
    attrs[1] &= ~termios.OPOST
    attrs[2] &= ~(termios.CSIZE | termios.PARENB)
    attrs[2] |= termios.CS8 | termios.CREAD | termios.CLOCAL
    attrs[3] &= ~(termios.ECHO | termios.ECHONL | termios.ICANON | termios.ISIG | termios.IEXTEN)
    attrs[4] = termios.B115200
    attrs[5] = termios.B115200
    attrs[6][termios.VMIN] = 0
    attrs[6][termios.VTIME] = 0
    termios.tcsetattr(fd, termios.TCSANOW, attrs)


def main():
    if len(sys.argv) < 2:
        print("用法: python3 tools/board_cli.py <COMMAND> [ARGS...]")
        sys.exit(1)

    cmd = " ".join(sys.argv[1:])
    port = find_vuart_port(os.environ.get("TARGET_LOCATION", ""))
    fd = os.open(port, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
    try:
        configure(fd)
        os.write(fd, (cmd + "\r\n").encode("utf-8"))
        is_async = cmd.upper().startswith(("TEST", "HEARTBEAT", "SEND_SMS"))
        deadline = time.monotonic() + (15.0 if is_async else 2.5)
        chunks = []
        while time.monotonic() < deadline:
            r, _, _ = select.select([fd], [], [], 0.2)
            if r:
                data = os.read(fd, 4096)
                if data:
                    chunks.append(data)
                    text = b"".join(chunks).decode("utf-8", errors="replace")
                    if "\n" in text and not is_async:
                        break
                    if (
                        "OK test sent" in text
                        or "OK heartbeat sent" in text
                        or "OK sms sent" in text
                        or "ERR " in text
                    ):
                        break
        print(b"".join(chunks).decode("utf-8", errors="replace").strip())
    finally:
        os.close(fd)


if __name__ == "__main__":
    main()
