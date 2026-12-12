#!/usr/bin/env python3
"""Build SuDokuL as a static SDL2 executable for the Z-Core 320x240 LCD."""
from pathlib import Path
import argparse
import concurrent.futures
import json
import os
import subprocess

ROOT = Path(__file__).resolve().parents[1]
TTF_TARBALL = 'SDL2_ttf-2.24.0.tar.gz'
p = argparse.ArgumentParser(description=__doc__)
for name in ('source', 'output', 'sdl-prefix'):
    p.add_argument('--' + name, type=Path, required=True)
p.add_argument('--cxx', required=True)
p.add_argument('--native', action='store_true', help='host build against build/sdl2-host for visual checks')
p.add_argument('--ttf-tarball', type=Path, help='SDL2_ttf release tarball for --native')
a = p.parse_args()
source = a.source.resolve()
src = source / 'SuDokuLVS2019/src'
work = source / 'zcore-build'
work.mkdir(exist_ok=True)
subprocess.run(['python3', str(ROOT / 'scripts/prepare-sudokul.py'), str(source)], check=True)


def host_ttf():
    """Static host SDL2_ttf (bundled FreeType, no HarfBuzz) against the host Z-Core SDL."""
    out = ROOT / 'build/sdl-ttf-host'
    lib = out / '.libs/libSDL2_ttf.a'
    if lib.exists():
        return out
    tree = out / 'src'
    tree.mkdir(parents=True, exist_ok=True)
    if not (tree / 'configure').exists():
        subprocess.run(['tar', '-xf', str(a.ttf_tarball), '--strip-components=1', '-C', str(tree)], check=True)
    sdl = ROOT / 'build/sdl2-host'
    env = dict(os.environ, SDL_CFLAGS=f'-I{sdl}/include -I{ROOT}/sources/SDL2-2.30.12/include',
               SDL_LIBS=f'{sdl}/build/.libs/libSDL2.a -lm -lpthread')
    subprocess.run([str(tree / 'configure'), '--disable-shared', '--enable-static', '--disable-sdltest',
                    '--enable-freetype-builtin', '--disable-harfbuzz', '--disable-freetype-shared'],
                   cwd=out, check=True, env=env)
    subprocess.run(['make', '-j4'], cwd=out, check=True)
    return out


def host_image():
    """Static host SDL2_image (PNG only), same recipe as build-native-ports.py."""
    out = ROOT / 'build/sdl-image-host'
    if (out / '.libs/libSDL2_image.a').exists():
        return out
    tree = out / 'src'
    tree.mkdir(parents=True, exist_ok=True)
    if not (tree / 'configure').exists():
        subprocess.run(['tar', '-xf', str(ROOT / 'sources/games/SDL2_image-2.8.4.tar.gz'),
                        '--strip-components=1', '-C', str(tree)], check=True)
    sdl = ROOT / 'build/sdl2-host'
    env = dict(os.environ, SDL_CFLAGS=f'-I{sdl}/include -I{ROOT}/sources/SDL2-2.30.12/include',
               SDL_LIBS=f'{sdl}/build/.libs/libSDL2.a -lm -lpthread')
    subprocess.run([str(tree / 'configure'), '--disable-shared', '--enable-static', '--disable-sdltest',
                    '--disable-samples', '--enable-png', '--disable-png-shared', '--disable-stb-image',
                    '--disable-imageio', '--disable-jpg', '--disable-webp', '--disable-avif', '--disable-tif',
                    '--disable-jxl'], cwd=out, check=True, env=env)
    subprocess.run(['make', '-j4'], cwd=out, check=True)
    return out


flags = ['-std=gnu++11', '-O2', '-fPIC', '-fno-strict-aliasing', '-w',
         '-DLINUX', '-DPC', '-DMOUSE_INPUT', '-DZCORE', '-DLOW_RES', '-DNDEBUG',
         '-I' + str(ROOT / 'userspace/ports/sudokul-compat'), '-I' + str(src)]
if a.native:
    if not a.ttf_tarball:
        raise SystemExit('--native needs --ttf-tarball')
    ttf = host_ttf()
    image = host_image()
    flags += ['-I' + str(ROOT / 'build/sdl2-host/include'), '-I' + str(ROOT / 'sources/SDL2-2.30.12/include'),
              '-I' + str(ttf / 'src'), '-I' + str(image / 'src/include')]
    libs = [str(ttf / '.libs/libSDL2_ttf.a'), str(image / '.libs/libSDL2_image.a'),
            str(ROOT / 'build/sdl2-host/build/.libs/libSDL2.a'), '-lpng16', '-lz']
    link = []
else:
    flags += ['-I' + str(a.sdl_prefix / 'include/SDL2'), '-march=rv32imac_zicsr_zifencei', '-mabi=ilp32']
    libs = [str(a.sdl_prefix / 'lib' / n) for n in ('libSDL2_ttf.a', 'libSDL2_image.a', 'libpng16.a', 'libz.a', 'libSDL2.a')]
    link = ['-static', '-Wl,-elf2flt=-r -s262144']

files = sorted(src.glob('*.cpp'))
for sub in ('fonts_include', 'graphics_include/all_res', 'graphics_include/low_res'):
    files += sorted((src / sub).glob('*.cpp'))
signature = json.dumps([a.cxx, flags])
stamp = work / ('native' if a.native else 'target') / 'build-config.json'
stamp.parent.mkdir(exist_ok=True)
reuse = stamp.is_file() and stamp.read_text() == signature
header_time = max(f.stat().st_mtime for f in src.rglob('*.h'))


def compile_(f):
    obj = stamp.parent / ('.'.join(f.relative_to(src).parts) + '.o')
    if reuse and obj.exists() and obj.stat().st_mtime >= max(header_time, f.stat().st_mtime):
        return obj
    subprocess.run([a.cxx, *flags, '-c', str(f), '-o', str(obj)], check=True)
    return obj


with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
    objects = list(pool.map(compile_, files))
stamp.write_text(signature)
a.output.parent.mkdir(parents=True, exist_ok=True)
subprocess.run([a.cxx, *flags, *link, *map(str, objects), *libs, '-lm', '-lpthread', '-o', str(a.output)], check=True)
