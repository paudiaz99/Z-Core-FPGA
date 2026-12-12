#!/usr/bin/env python3
"""Cross-build Linux bFLT applications from the vendored board sources."""
import argparse
from pathlib import Path
import re
import shutil
import subprocess

p = argparse.ArgumentParser(description=__doc__)
p.add_argument('--cc', required=True)
p.add_argument('--source', type=Path, required=True)
p.add_argument('--target', type=Path, required=True)
p.add_argument('--sdl-prefix', type=Path, required=True)
p.add_argument('--only', default='',
               help='comma-separated subset of programs to build (default: all)')
p.add_argument('--doom-engine', type=Path, default=None)
p.add_argument('--doom-wad', type=Path, default=None)
a=p.parse_args()
src=a.source.resolve(); target=a.target.resolve()
ROOT=Path(__file__).resolve().parents[1]
out=src/'out'; out.mkdir(exist_ok=True)
flags=['-O2','-fPIC','-fno-strict-aliasing','-march=rv32imac_zicsr_zifencei',
       '-mabi=ilp32','-static','-Wl,-elf2flt=-r -s65536','-I'+str(src/'compat'),'-I'+str(src/'include')]
bindir=target/'usr/bin'; bindir.mkdir(parents=True,exist_ok=True)
only={n for n in a.only.split(',') if n} or None
def enabled(name):
    return only is None or name in only
def build(name, files, extra=(), libs=()):
    if not enabled(name): return
    subprocess.run([a.cc,*flags,*extra,*map(str,files),*libs,'-o',str(out/name)],check=True)
    shutil.copy2(out/name,bindir/name)
    (bindir/name).chmod(0o755)

build('lcd-bench',[src/'lcd-bench.c'])
build('touch-events',[src/'touch-events.c'])
build('perf',[src/'perf.c'])
build('zcore-counters',[src/'counters.c'])
build('zcore-membench',[src/'membench.c'])
# The bare-metal FPGA benchmark copies (fpga-dhrystone/whetstone/stream) are
# not installed: the original timed benchmarks below cover them.
for name in ['ptr-chase','wb3d']:
    path=src/'benchmarks'/name/(name+'.c')
    opts=['-DVGA_BLIT=0'] if name=='wb3d' else []
    build(name,[path],opts)
    if name=='ptr-chase':
        quick=out/'ptr-quick.c'
        quick.write_text(path.read_text().replace('(1u << 20)','(1u << 12)').replace(
            'for (unsigned s = 0; s < NSIZES; s++)',
            'for (unsigned s = 0; s < NSIZES && ws_bytes[s] <= 65536; s++)'))
        build(name+'-quick',[quick],['-DMAX_BYTES=65536'])

# Preserve the upstream timed kernels. Only modern C declarations in the
# Dhrystone driver need adjustment; its two modules compile separately (no LTO).
original=src/'benchmarks/original'
dhry=out/'dhry_1-linux.c'
text=(original/'dhry_1.c').read_text().replace('extern char     *malloc ();',
    '#include <stdlib.h>\n#include <string.h>').replace('extern  int     times ();',
    'extern clock_t times (struct tms *);')
dhry.write_text(text)
build('dhrystone',[dhry,original/'dhry_2.c'],
      ['-I'+str(original),'-std=gnu89','-fno-builtin','-DHZ=100'])
build('whetstone',[original/'whetstone.c'],libs=['-lm'])
build('stream',[original/'stream.c'],['-DSTREAM_ARRAY_SIZE=131072'],libs=['-lm'])
build('stream-quick',[original/'stream.c'],['-DSTREAM_ARRAY_SIZE=16384'],libs=['-lm'])
# Removed programs: delete copies left in the target by earlier builds.
REMOVED=['dhrystone-quick','whetstone-quick','lavat','sdl-demo',
         'fpga-dhrystone','fpga-whetstone','fpga-stream',
         'fpga-dhrystone-quick','fpga-whetstone-quick','fpga-stream-quick',
         'lmbench-bw_mem','lmbench-lat_mem_rd','lmbench-lat_syscall']
for obsolete in REMOVED:
    (bindir/obsolete).unlink(missing_ok=True)
for obsolete in ['lavat','lmbench','lmbench-notice']:
    (target/'usr/share/zcore/licenses'/obsolete).unlink(missing_ok=True)

cm=src/'benchmarks/coremark'
cmfiles=[cm/n for n in ['core_main.c','core_list_join.c','core_matrix.c','core_state.c','core_util.c','core_portme.c']]
build('coremark',cmfiles,['-I'+str(cm),'-DITERATIONS=0','-DPERFORMANCE_RUN=1',
    '-DMULTITHREAD=1','-DMEM_LOCATION="Linux heap"','-DFLAGS_STR="-O2 RV32IMAC ILP32"'])
build('touch-demo', [src/'touch-demo.c'], ['-I'+str(a.sdl_prefix/'include/SDL2')],
      [str(a.sdl_prefix/'lib/libSDL2.a'), '-lm', '-lpthread'])
build('arcade', [src/'arcade/arcade.c', src/'arcade/logic.c'],
      ['-I'+str(a.sdl_prefix/'include/SDL2')],
      [str(a.sdl_prefix/'lib/libSDL2.a'), '-lm', '-lpthread'])
build('2048', [src/'2048/game2048.c', src/'2048/logic.c'],
      ['-I'+str(a.sdl_prefix/'include/SDL2'), '-I'+str(src/'2048')],
      [str(a.sdl_prefix/'lib/libSDL2.a'), '-lm', '-lpthread'])
if enabled('arcade'):
    for alias in ('snake', 'tetris'):
        (bindir/alias).unlink(missing_ok=True)
        (bindir/alias).symlink_to('arcade')
doom=src/'doom'; engine=(a.doom_engine or (ROOT/'games'/'z-core-doom'/'src')).resolve(); platform=doom/'linux'
sources=re.search(r'SOURCES_doom := \\\n(.*?)\$\(NULL\)',(engine/'sources.mk').read_text(),re.S).group(1)
files=[engine/n for n in re.findall(r'[a-z_]+\.c',sources) if n not in ['d_main.c','s_sound.c']]
files += [engine/'riscv'/n for n in ['d_main.c','i_net.c','i_sound.c','s_sound.c']]
files += [platform/n for n in ['i_main.c','i_system.c','i_video.c','console.c']]
build('doom',files,['-DNORMALUNIX','-DZCORE_DOOM','-I'+str(engine),'-I'+str(engine/'riscv')])
if enabled('doom'):
    wad=a.doom_wad or (ROOT/'sources'/'games'/'doom1.wad')
    if not wad.is_file():
        raise SystemExit(f'Doom WAD not found: {wad}')
    data=target/'usr/share/doom'; data.mkdir(parents=True,exist_ok=True)
    shutil.copy2(wad,data/'doom1.wad')
licenses=target/'usr/share/zcore/licenses'; licenses.mkdir(parents=True,exist_ok=True)
for source,name in [(doom/'LICENSE','doom'),(src/'arcade/LICENSE','arcade'),(cm/'LICENSE.md','coremark'),
                    (original/'whetstone.c','whetstone-source-notice'),
                    (original/'stream.c','stream-source-notice'),
                    (original/'dhry.h','dhrystone-source-notice')]:
    shutil.copy2(source,licenses/name)
