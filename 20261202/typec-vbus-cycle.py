#!/usr/bin/env python3
# Type-C VBUS(GPIO2_A2)断电-上电循环:
# 给 USB-SATA 桥/硬盘盒一次真实的断电复位,解决软重启后枚举失败问题。
# 用法: typec-vbus-cycle.py [断电秒数,默认2]
import mmap, struct, sys, time

BASE = 0xff780000        # RK3399 GPIO2 控制器
DR_L = 0x0000
DDR_L = 0x0008
BIT = 1 << 2             # GPIO2_A2

hold = float(sys.argv[1]) if len(sys.argv) > 1 else 2.0

with open('/dev/mem', 'rb+') as f:
    m = mmap.mmap(f.fileno(), 0x1000, offset=BASE)
    ddr = struct.unpack('<I', m[DDR_L:DDR_L+4])[0]
    struct.pack_into('<I', m, DDR_L, ddr | BIT)          # A2 输出
    dr = struct.unpack('<I', m[DR_L:DR_L+4])[0]
    struct.pack_into('<I', m, DR_L, dr & ~BIT)           # VBUS OFF
    time.sleep(hold)
    struct.pack_into('<I', m, DR_L, (dr | BIT))          # VBUS ON
    m.close()
print(f"Type-C VBUS cycled (off {hold}s, now on)")
