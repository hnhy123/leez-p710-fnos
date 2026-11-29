#!/bin/bash
# Leez P710 (RK3399) 飞牛OS(fnOS) Type-C + WiFi 一键修复
# 适配内核: 6.18.18-trim
# 用法:
#   bash install.sh                 # 联网安装(jsdelivr CDN)
#   DRYRUN=1 bash install.sh        # 只检查不写入
#   bash install.sh ./rk3399-leez-p710-fnos-host.dtb   # 使用本地 dtb
set -e
B="https://cdn.jsdelivr.net/gh/hnhy123/leez-p710-fnos@main"
MD5_DTB="bc98947822b3505b15a48e7e6a811f83"
MD5_FW="a28a1af15eb8376a2a22eb806a00cf1f"

echo "== Leez P710 fnOS Type-C + WiFi fix =="
echo "内核: $(uname -r)"
if [ "$(uname -r)" != "6.18.18-trim" ]; then
    echo "警告: 本仓库模块/DTB 基于 6.18.18-trim,内核不同可能不适用。"
fi

# ---------- 1. Type-C: 替换 dtb (dwc3_0 dr_mode=host) ----------
DTB=$(ls -d /boot/dtb-*/rockchip/rk3399-leez-p710.dtb /boot/dtb/rockchip/rk3399-leez-p710.dtb 2>/dev/null | head -1)
if [ -n "$DTB" ]; then
    SRC="/tmp/fnos-host.dtb.$$"
    if [ $# -ge 1 ] && [ -f "$1" ]; then
        cp "$1" "$SRC"
    else
        wget -q -c -T 20 -t 3 -O "$SRC" "$B/rk3399-leez-p710-fnos-host.dtb"
    fi
    M=$(md5sum "$SRC" | awk '{print $1}')
    if [ "$M" != "$MD5_DTB" ]; then
        echo "dtb 校验失败 ($M),跳过 Type-C 部分。"
        rm -f "$SRC"
    else
        CUR=$(md5sum "$DTB" | awk '{print $1}')
        if [ "$CUR" = "$MD5_DTB" ]; then
            echo "Type-C dtb 已是修复版。"
        elif [ "$DRYRUN" = "1" ]; then
            echo "[dry-run] 将替换 $DTB (备份为 $DTB.orig-fnos)"
        else
            cp -a "$DTB" "$DTB.orig-fnos"
            cp "$SRC" "$DTB"
            sync
            echo "Type-C dtb 已替换(重启生效)。"
        fi
        rm -f "$SRC"
    fi
else
    echo "未找到 rk3399-leez-p710.dtb,跳过 Type-C 部分。"
fi

# ---------- 2. WiFi: brcmfmac 模块 + 固件 ----------
KM=/lib/modules/$(uname -r)
D=$KM/kernel/drivers/net/wireless/broadcom/brcm80211
mkdir -p $D/wcc $D/bca $D/cyw
for f in brcmutil.ko brcmfmac.ko; do
    wget -q -c -T 20 -t 3 -O $D/$f "$B/$f"
done
for v in wcc bca cyw; do
    wget -q -c -T 20 -t 3 -O $D/$v/brcmfmac-$v.ko "$B/brcmfmac-$v.ko"
done

mkdir -p /lib/firmware/brcm
FW=/lib/firmware/brcm/brcmfmac43456-sdio.bin
if [ "$(md5sum $FW 2>/dev/null | awk '{print $1}')" != "$MD5_FW" ]; then
    # 大文件,断点续传 + 重试直到 md5 匹配
    for t in 1 2 3 4 5 6 7 8; do
        wget -q -c -T 30 -O "$FW" "$B/firmware/brcmfmac43456-sdio.bin"
        [ "$(md5sum $FW | awk '{print $1}')" = "$MD5_FW" ] && break
        sleep 2
    done
fi
M=$(md5sum $FW | awk '{print $1}')
[ "$M" = "$MD5_FW" ] || { echo "固件校验失败 ($M),WiFi 部分未完成。"; exit 1; }
echo "固件校验: OK"
[ -f /lib/firmware/brcm/brcmfmac43456-sdio.txt.bak ] || cp /lib/firmware/brcm/brcmfmac43456-sdio.txt /lib/firmware/brcm/brcmfmac43456-sdio.txt.bak 2>/dev/null || true
wget -qO /lib/firmware/brcm/brcmfmac43456-sdio.txt "$B/firmware/brcmfmac43456-sdio.txt"

# ---------- 3. 加载 ----------
if [ "$DRYRUN" = "1" ]; then
    echo "[dry-run] WiFi 模块/固件已校验,正式运行将执行 depmod + modprobe。"
    exit 0
fi
depmod -a
rmmod brcmfmac 2>/dev/null || true
modprobe brcmutil
modprobe brcmfmac

echo "== 完成!网络接口: =="
ip -o link show | awk -F': ' '{print $2}'
echo "Type-C 部分需重启生效: reboot"
echo "WiFi 可在飞牛网页界面连接,或: dmesg | grep -i brcmf"
