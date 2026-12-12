#!/usr/bin/env python3
"""Build host copies of the five ports for real SDL/frame/input validation."""
from pathlib import Path
import shutil,subprocess
ROOT=Path(__file__).resolve().parents[1];OUT=ROOT/'build/game-ports';SOURCES=ROOT/'sources'/'games';ENGINES=ROOT/'games'
PREFIX=ROOT/'build/buildroot/host/riscv32-buildroot-linux-uclibc/sysroot/usr'
def call(*args):subprocess.run(list(map(str,args)),check=True)
def main():
 OUT.mkdir(parents=True,exist_ok=True)
 call('python3',ROOT/'scripts/test-sdl2.py')
 image=ROOT/'build/sdl-image-host';image_source=image/'src'
 if not (image_source/'configure').exists():
  image_source.mkdir(parents=True,exist_ok=True)
  call('tar','-xf',SOURCES/'SDL2_image-2.8.4.tar.gz','--strip-components=1','-C',image_source)
 sdl=ROOT/'build/sdl2-host'
 subprocess.run([str(image_source/'configure'),'--disable-shared','--enable-static','--disable-sdltest','--disable-samples','--enable-png','--disable-png-shared','--disable-stb-image','--disable-imageio',
                 '--disable-jpg','--disable-webp','--disable-avif','--disable-tif','--disable-jxl'],cwd=image,check=True,
                env=dict(__import__('os').environ,SDL_CFLAGS=f'-I{sdl}/include -I{ROOT}/sources/SDL2-2.30.12/include',
                         SDL_LIBS=f'{sdl}/build/.libs/libSDL2.a -lm -lpthread'))
 subprocess.run(['make','-j3'],cwd=image,check=True)
 for port,source,binary,compiler in [('wolf','wolf4sdl','wolf3d-host','g++'),('tyrian','opentyrian','opentyrian-host','gcc'),
                                   ('pop','sdlpop','prince-host','gcc'),('cave','nxengine-evo','cavestory-host','g++')]:
  copy=OUT/(source+'-host-src')
  shutil.copytree(ENGINES/source,copy,dirs_exist_ok=True,ignore=shutil.ignore_patterns('.git','zcore-build','.zcore-originals'))
  call('python3',ROOT/f'scripts/build-{port}.py','--source',copy,'--output',OUT/binary,
       '--cxx' if compiler=='g++' else '--cc',compiler,'--sdl-prefix',PREFIX,'--native')
 call('python3',ROOT/'scripts/prepare-cave-data.py','--original',SOURCES/'cavestory/CaveStory',
      '--engine',ENGINES/'nxengine-evo','--output',OUT/'cave-data','--sdl-include',ROOT/'sources/SDL2-2.30.12/include')
 mage=OUT/'mage';mage.mkdir(exist_ok=True)
 call('python3',ROOT/'scripts/prepare-mage.py',ENGINES/'mage-embler',mage)
 # The host-only test interpreter executes fixed-width RV32IM instructions.
 assembly=mage/'mage-engine.S'
 assembly.write_text('.option norvc\n'+assembly.read_text())
 (mage/'stubs.S').write_text('.bss\n.balign 16\n.globl zcore_mage_buffers,zcore_mage_keyboard,zcore_mage_display,zcore_mage_ticks\nzcore_mage_buffers: .space 1125376\nzcore_mage_keyboard: .space 8\nzcore_mage_display: .space 4\nzcore_mage_ticks: .space 4\n')
 call(ROOT/'build/buildroot/host/bin/riscv32-buildroot-linux-uclibc-gcc','-march=rv32imac_zicsr_zifencei','-mabi=ilp32',
      '-nostdlib','-nostartfiles','-Wl,--no-relax,-Ttext=0x10000000,-e,zcore_mage_step',mage/'mage-engine.S',mage/'stubs.S','-o',mage/'mage-test.elf')
 call('gcc','-O2','-I'+str(sdl/'include'),'-I'+str(ROOT/'sources/SDL2-2.30.12/include'),ROOT/'userspace/ports/mage.c',
      ROOT/'tests/mage_vm.c',sdl/'build/.libs/libSDL2.a','-lm','-lpthread','-o',OUT/'mage-host')
 print('Native port binaries ready: make test-ports')
if __name__=='__main__':main()
