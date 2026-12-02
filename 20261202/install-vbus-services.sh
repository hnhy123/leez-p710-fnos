#!/bin/bash
# ============================================================
# 安装 Type-C VBUS 自愈服务
# 修复: 软重启后 USB-SATA 硬盘盒(如 JMS578)不识别
#   - typec-vbus-drop.service  : 关机/重启时给 VBUS 断电(让硬盘盒冷启动)
#   - typec-vbus-check.service : 开机仅在异常时断电复位兜底
# 用法: sudo bash install-vbus-services.sh
# ============================================================
set -e
DIR="$(cd "$(dirname "$0")" && pwd)"

[ "$(id -u)" = "0" ] || { echo "请用 root 运行"; exit 1; }

install -m 0755 "$DIR/typec-vbus-drop.sh"   /usr/local/bin/typec-vbus-drop.sh
install -m 0755 "$DIR/typec-vbus-check.sh"  /usr/local/bin/typec-vbus-check.sh
install -m 0755 "$DIR/typec-vbus-cycle.py"  /usr/local/bin/typec-vbus-cycle.py
install -m 0644 "$DIR/typec-vbus-drop.service"  /etc/systemd/system/typec-vbus-drop.service
install -m 0644 "$DIR/typec-vbus-check.service" /etc/systemd/system/typec-vbus-check.service

systemctl daemon-reload
systemctl enable typec-vbus-drop.service typec-vbus-check.service

echo "已安装并启用:"
echo "  typec-vbus-drop.service  (关机/重启时 VBUS 断电)"
echo "  typec-vbus-check.service (开机异常时 VBUS 复位兜底)"
echo ""
echo "手动测试: python3 /usr/local/bin/typec-vbus-cycle.py 10"
