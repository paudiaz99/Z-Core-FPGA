#!/usr/bin/env python3
"""Build SDLPoP with the Z-Core SDL and PNG libraries."""
from pathlib import Path
import argparse,subprocess
ROOT=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser(description=__doc__)
for name in ('source','output','sdl-prefix'):p.add_argument('--'+name,type=Path,required=True)
p.add_argument('--cc',required=True);p.add_argument('--native',action='store_true');a=p.parse_args()
subprocess.run(['python3',str(ROOT/'scripts/prepare-pop.py'),str(a.source)],check=True)
flags=['-O2','-fPIC','-fno-strict-aliasing','-fwrapv','-D_GNU_SOURCE','-DNDEBUG','-I'+str(a.sdl_prefix/'include/SDL2')]
libs=[str(a.sdl_prefix/'lib'/name) for name in ('libSDL2_image.a','libpng16.a','libz.a','libSDL2.a')]
if a.native:
 flags+=['-I'+str(ROOT/'build/sdl2-host/include'),'-I'+str(ROOT/'sources/SDL2-2.30.12/include'),'-I'+str(ROOT/'build/sdl-image-host/src/include')]
 libs=[str(ROOT/'build/sdl-image-host/.libs/libSDL2_image.a'),str(ROOT/'build/sdl2-host/build/.libs/libSDL2.a'),'-lpng16','-lz']
else:flags+=['-march=rv32imac_zicsr_zifencei','-mabi=ilp32','-static','-Wl,-elf2flt=-r -s131072']
a.output.parent.mkdir(parents=True,exist_ok=True)
subprocess.run([a.cc,*flags,*map(str,sorted((a.source/'src').glob('*.c'))),*libs,'-lm','-lpthread','-o',str(a.output)],check=True)
