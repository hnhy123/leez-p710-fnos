#!/bin/bash
# ============================================================
# 开机自检 Type-C:仅在异常时给 VBUS 断电复位(兜底保险)
# 正常情况(盘已枚举)绝不动作,不会打断已挂载的盘
# 安装: /usr/local/bin/typec-vbus-check.sh
# 服务: typec-vbus-check.service (WantedBy=multi-user.target)
# ============================================================
set +e

# 等系统启动稳定、首次枚举完成
sleep 20

# 找出所有属于 Type-C 控制器(fe800000)的 USB 总线(HS/SS 可能各一条)
TC_BUSES=""
for u in /sys/bus/usb/devices/usb*; do
    rp=$(readlink -f "$u" 2>/dev/null)
    case "$rp" in
        *fe800000*) TC_BUSES="$TC_BUSES $(basename "$u")";;
    esac
done

if [ -z "$TC_BUSES" ]; then
    echo "Type-C USB 控制器未找到,退出"
    exit 0
fi

# 统计 Type-C 总线上已枚举的设备(排除 root hub)
has_dev=0
for b in $TC_BUSES; do
    n=$(ls -d /sys/bus/usb/devices/${b}-* 2>/dev/null | wc -l)
    has_dev=$((has_dev + n))
done

partner=0
[ -d /sys/class/typec/port0-partner ] && partner=1

echo "Type-C 总线:$TC_BUSES | 已枚举设备: $has_dev | CC伙伴: $partner"

if [ "$partner" -eq 0 ]; then
    echo "Type-C 上没插设备,跳过"
    exit 0
fi

# 正常情况: 设备已枚举且存在 SCSI 磁盘 -> 不动
if [ "$has_dev" -gt 0 ] && ls /sys/block/sd* >/dev/null 2>&1; then
    echo "设备已枚举且磁盘在,跳过"
    exit 0
fi

echo "检测到异常(CC 有设备但 USB/磁盘未就绪),执行 VBUS 断电复位 10 秒..."
/usr/bin/python3 /usr/local/bin/typec-vbus-cycle.py 10

for i in $(seq 1 20); do
    sleep 2
    if ls /sys/block/sd* >/dev/null 2>&1; then
        echo "复位成功: 磁盘已识别 (等待 $((i*2)) 秒)"
        exit 0
    fi
done
echo "复位后仍未识别,请检查硬盘盒供电/线材"
exit 0
