#!/usr/bin/env python3
"""Compatibility entry point for Linux tests of the authoritative FPGA RTL."""
from pathlib import Path
import argparse
import subprocess
import sys
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('variant', choices=['fpga','core'])
p.add_argument('suite', choices=['control','linux','trap','stall','counter','usercounter','cache','branch','ras'])
p.add_argument('--cross',default='riscv32-unknown-elf-')
a=p.parse_args()
if a.variant != 'fpga':
    p.error('Linux uses ../Z-Core-FPGA; run standalone CPU tests from ../Z-Core/tb')
root=Path(__file__).resolve().parents[1]
raise SystemExit(subprocess.call([sys.executable,str(root/'scripts/test-rtl.py'),a.suite,'--cross',a.cross]))
