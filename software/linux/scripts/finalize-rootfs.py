#!/usr/bin/env python3
"""Set sufficient stacks and verify applications before embedding the rootfs."""
from pathlib import Path
import struct
import sys

root=Path(sys.argv[1])
# Programs removed from the image (unused demos and duplicate benchmarks).
for name in ['lavat','sdl-demo','fpga-dhrystone','fpga-whetstone','fpga-stream',
             'fpga-dhrystone-quick','fpga-whetstone-quick','fpga-stream-quick',
             'lmbench-bw_mem','lmbench-lat_mem_rd','lmbench-lat_syscall']:
    (root/'usr/bin'/name).unlink(missing_ok=True)
for name in ['lavat','lmbench','lmbench-notice']:
    (root/'usr/share/zcore/licenses'/name).unlink(missing_ok=True)
names=['lcd-bench','htop','lscpu','nano','vim','perf','zcore-counters','zcore-membench','oledmon','doom','arcade','coremark',
       'dhrystone','whetstone','stream','ptr-chase','wb3d',
       'stream-quick','ptr-chase-quick']
for port in ('wolf3d-bin', 'opentyrian-bin', 'mage-embler', 'prince-bin', 'cavestory-bin'):
    if (root/'usr/bin'/port).exists(): names.append(port)
for name in names:
    path=root/'usr/bin'/name
    if not path.exists(): continue
    data=bytearray(path.read_bytes())
    if data[:4]!=b'bFLT' or struct.unpack_from('>I',data,4)[0]!=4:
        raise SystemExit(f'{path}: expected bFLT revision 4')
    if not struct.unpack_from('>I',data,36)[0] & 1:
        raise SystemExit(f'{path}: bFLT must load text and data together in RAM (-elf2flt=-r)')
    stack = {'wolf3d-bin': 131072, 'opentyrian-bin': 262144, 'prince-bin': 131072, 'cavestory-bin': 262144}.get(name, 65536)
    struct.pack_into('>I',data,24,stack)
    path.write_bytes(data)
    print(f'{name}: {len(data)} bytes, {stack//1024} KiB stack')
