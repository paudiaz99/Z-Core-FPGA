#!/usr/bin/env python3
"""Stage freeware Cave Story data and extract engine tables from Doukutsu.exe."""
from pathlib import Path
import argparse,shutil,subprocess
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--original',type=Path,required=True);p.add_argument('--engine',type=Path,required=True);p.add_argument('--output',type=Path,required=True);p.add_argument('--cxx',default='g++');p.add_argument('--sdl-include',type=Path,required=True)
a=p.parse_args();out=a.output.resolve();out.mkdir(parents=True,exist_ok=True);engine=a.engine.resolve()
shutil.copytree(a.original/'data',out/'data',dirs_exist_ok=True)
shutil.copytree(engine/'data',out/'data',dirs_exist_ok=True)
shutil.copy2(a.original/'Doukutsu.exe',out/'Doukutsu.exe')
extract=out/'nxextract'
subprocess.run([a.cxx,'-std=c++11','-O1','-I'+str(engine),'-I'+str(engine/'deps'),'-I'+str(a.sdl_include),*map(str,sorted((engine/'src/extract').glob('*.cpp'))),str(engine/'src/stagedata.cpp'),str(engine/'src/common/misc.cpp'),str(engine/'src/Utils/Logger.cpp'),'-lpthread','-lm','-o',str(extract)],check=True)
subprocess.run([str(extract)],cwd=out,check=True)
# The board is silent; keep the original graphics, scripts and game maps.
for name in ('org','pxt','wavetable.dat','music_dirs.json','music.json'):
 p=out/'data'/name
 if p.is_dir():shutil.rmtree(p)
 elif p.exists():p.unlink()
