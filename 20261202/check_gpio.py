#!/usr/bin/env python3
import mmap, struct
base = 0xff780000
with open('/dev/mem', 'rb+') as f:
    m = mmap.mmap(f.fileno(), 0x1000, offset=base)
    dr = struct.unpack('<I', m[0x0:0x4])[0]    # SWPORT_DR_L
    ddr = struct.unpack('<I', m[0x8:0xC])[0]   # SWPORT_DDR_L
    m.close()
print(f"GPIO2 DR_L={dr:#010x} (A2 level={ (dr>>2)&1 }), DDR_L={ddr:#010x} (A2 dir={'OUT' if (ddr>>2)&1 else 'IN'})")
