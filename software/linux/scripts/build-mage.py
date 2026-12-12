#!/usr/bin/env python3
"""Build the original Mage Embler assembly as a Linux SDL application."""
from pathlib import Path
import argparse,subprocess
ROOT=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser(description=__doc__);p.add_argument('--source',type=Path,required=True);p.add_argument('--output',type=Path,required=True);p.add_argument('--cc',required=True);p.add_argument('--sdl-prefix',type=Path,required=True)
a=p.parse_args();work=a.source.resolve()/'zcore-build';a.output.parent.mkdir(parents=True,exist_ok=True)
subprocess.run(['python3',str(ROOT/'scripts/prepare-mage.py'),str(a.source),str(work)],check=True)
subprocess.run([a.cc,'-march=rv32imac_zicsr_zifencei','-mabi=ilp32','-O2','-I'+str(ROOT/'userspace/include'),'-fPIC','-static','-Wl,-elf2flt=-r -s65536','-I'+str(a.sdl_prefix/'include/SDL2'),str(ROOT/'userspace/ports/mage.c'),str(work/'mage-engine.S'),str(a.sdl_prefix/'lib/libSDL2.a'),'-lm','-lpthread','-o',str(a.output)],check=True)
