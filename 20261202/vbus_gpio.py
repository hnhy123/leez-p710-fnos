#!/usr/bin/env python3
# 强制 GPIO2_A2 为输出、高电平(打开 Type-C VBUS)
import mmap, struct, sys
on = len(sys.argv) < 2 or sys.argv[1] != "off"
base = 0xff780000
with open('/dev/mem', 'rb+') as f:
    m = mmap.mmap(f.fileno(), 0x1000, offset=base)
    ddr = struct.unpack('<I', m[0x8:0xC])[0]
    ddr |= (1 << 2)                       # A2 输出
    struct.pack_into('<I', m, 0x8, ddr)
    dr = struct.unpack('<I', m[0x0:0x4])[0]
    dr = (dr | (1 << 2)) if on else (dr & ~(1 << 2))
    struct.pack_into('<I', m, 0x0, dr)
    m.close()
print("GPIO2_A2 -> OUT", "HIGH(VBUS ON)" if on else "LOW(VBUS OFF)")
