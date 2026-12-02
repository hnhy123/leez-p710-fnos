#!/bin/bash
# ============================================================
# 关机/重启时把 Type-C VBUS(GPIO2_A2)拉低
# 目的: 让硬盘盒在下一次开机时得到一次干净的冷启动
# 只写 DR 寄存器,不解绑任何驱动(避免遗留异常引脚状态)
# 安装: /usr/local/bin/typec-vbus-drop.sh
# ============================================================
set +e

# GPIO2_A2 输出低(VBUS OFF);同时确保方向为输出
python3 - <<'PY'
import mmap, struct
try:
    with open('/dev/mem', 'rb+') as f:
        m = mmap.mmap(f.fileno(), 0x1000, offset=0xff780000)
        ddr = struct.unpack('<I', m[0x8:0xC])[0]
        struct.pack_into('<I', m, 0x8, ddr | (1 << 2))     # A2 输出
        dr = struct.unpack('<I', m[0x0:0x4])[0]
        struct.pack_into('<I', m, 0x0, dr & ~(1 << 2))     # VBUS OFF
        m.close()
except Exception:
    pass
PY

# 保持断电 1 秒(硬盘盒电容放电)
sleep 1
