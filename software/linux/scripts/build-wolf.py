#!/usr/bin/env python3
"""Build a prepared Wolf4SDL port using either the native or RV32 toolchain."""
from pathlib import Path
import argparse
import subprocess

ROOT = Path(__file__).resolve().parents[1]
p = argparse.ArgumentParser(description=__doc__)
p.add_argument('--source', type=Path, required=True)
p.add_argument('--output', type=Path, required=True)
p.add_argument('--cxx', required=True)
p.add_argument('--sdl-prefix', type=Path, required=True)
p.add_argument('--native', action='store_true')
a = p.parse_args()
source = a.source.resolve()
subprocess.run(['python3', str(ROOT / 'scripts/prepare-wolf.py'), str(source)], check=True)
flags = ['-O2', '-fPIC', '-fno-strict-aliasing', '-fno-exceptions', '-fno-rtti',
         '-DVERSIONALREADYCHOSEN', '-DCARMACIZED', '-DUPLOAD', '-DNDEBUG',
         '-I' + str(a.sdl_prefix / 'include/SDL2')]
library = a.sdl_prefix / 'lib/libSDL2.a'
if not a.native: flags += ['-march=rv32imac_zicsr_zifencei', '-mabi=ilp32', '-static', '-Wl,-elf2flt=-r -s131072']
else:
    flags += ['-I' + str(ROOT / 'build/sdl2-host/include'), '-I' + str(ROOT / 'sources/SDL2-2.30.12/include')]
    library = ROOT / 'build/sdl2-host/build/.libs/libSDL2.a'
a.output.parent.mkdir(parents=True, exist_ok=True)
subprocess.run([a.cxx, *flags, *map(str, sorted(source.glob('*.cpp'))),
                str(library), '-lm', '-lpthread', '-o', str(a.output)], check=True)
