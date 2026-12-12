#!/usr/bin/env python3
"""Build NXEngine-evo as a static Linux SDL executable."""
from pathlib import Path
import argparse,subprocess,concurrent.futures,json
ROOT=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser(description=__doc__)
for name in ('source','output','sdl-prefix'):p.add_argument('--'+name,type=Path,required=True)
p.add_argument('--reuse-existing',action='store_true',help='Reuse objects from this same compiler/flag configuration when sources and headers are older')
p.add_argument('--cxx',required=True);p.add_argument('--native',action='store_true');a=p.parse_args();source=a.source.resolve();work=source/'zcore-build';work.mkdir(exist_ok=True)
subprocess.run(['python3',str(ROOT/'scripts/prepare-cave.py'),str(source)],check=True)
flags=['-std=c++11','-O1','-fPIC','-fno-strict-aliasing','-fwrapv','-DNDEBUG','-D_GNU_SOURCE','-DUNIX_LIKE','-DDATADIR="/usr/share/nxengine/data/"','-I'+str(source),'-I'+str(source/'deps'),'-I'+str(a.sdl_prefix/'include/SDL2')]
libs=[str(a.sdl_prefix/'lib'/name) for name in ('libSDL2_image.a','libpng16.a','libz.a','libSDL2.a')]
link=[]
if a.native:
 flags+=['-I'+str(ROOT/'build/sdl2-host/include'),'-I'+str(ROOT/'sources/SDL2-2.30.12/include'),'-I'+str(ROOT/'build/sdl-image-host/src/include')]
 libs=[str(ROOT/'build/sdl-image-host/.libs/libSDL2_image.a'),str(ROOT/'build/sdl2-host/build/.libs/libSDL2.a'),'-lpng16','-lz']
else:flags+=['-march=rv32imac_zicsr_zifencei','-mabi=ilp32'];link=['-static','-Wl,-elf2flt=-r -s262144']
signature=json.dumps([a.cxx,flags,libs,link])
stamp=work/'build-config.json'
reuse=a.reuse_existing and stamp.is_file() and stamp.read_text()==signature
files=[f for f in sorted((source/'src').rglob('*.cpp')) if f.parts[-2]!='extract' and ('sound' not in f.parts or f.name=='SoundManager.cpp')]
header_time=max(f.stat().st_mtime for f in source.rglob('*') if f.suffix in ('.h','.hpp'))
def compile_(f):
 obj=work/('.'.join(f.relative_to(source).parts)+'.o')
 if reuse and obj.exists() and obj.stat().st_mtime>=max(header_time,f.stat().st_mtime):return obj
 subprocess.run([a.cxx,*flags,'-c',str(f),'-o',str(obj)],check=True);return obj
with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:objects=list(pool.map(compile_,files))
a.output.parent.mkdir(parents=True,exist_ok=True)
dependencies=[*objects,*[Path(lib) for lib in libs if not lib.startswith('-')]]
if not (reuse and a.output.exists() and a.output.stat().st_mtime>=max(f.stat().st_mtime for f in dependencies)):
 subprocess.run([a.cxx,*flags,*link,*map(str,objects),*libs,'-lm','-lpthread','-o',str(a.output)],check=True)

stamp.write_text(signature)
