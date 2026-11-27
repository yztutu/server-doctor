#!/usr/bin/env bash
# server-doctor installer
set -e
URL="https://raw.githubusercontent.com/yztutu/server-doctor/main/server-doctor.sh"
DEST="/usr/local/bin/server-doctor"
if [ "$(id -u)" != "0" ]; then echo "请用 root 运行，或手动下载 server-doctor.sh"; exit 1; fi
curl -fsSL "$URL" -o "$DEST"
chmod +x "$DEST"
echo "已安装：$DEST"
server-doctor --version
