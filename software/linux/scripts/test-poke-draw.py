#!/usr/bin/env python3
"""Test actual patched renderer: profiling off/on must preserve pixels/callbacks."""
import argparse,json,os
from pathlib import Path
import subprocess
ROOT=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--source',type=Path,required=True);p.add_argument('--output',type=Path,default=ROOT/'build/poke-draw-test')
a=p.parse_args();a.output.mkdir(parents=True,exist_ok=True)
results=[]
for enabled in (False,True):
 binary=a.output/('profile' if enabled else 'plain')
 flags=['cc','-O2','-fno-strict-aliasing','-DPORTABLE','-DPLATFORM_SDL2','-DRENDERER_FAST_DRAW','-DUBFIX','-DMODERN=1','-iquote',str(a.source/'include'),'-iquote',str(a.source/'src/platform')]
 if enabled:flags+=['-DZCORE_POKE_DRAW_PROFILE']
 with (a.output/(binary.name+'-compile.log')).open('w') as log:
  subprocess.run([*flags,str(ROOT/'tests/poke_renderer.c'),str(a.source/'src/platform/gba_fast_draw.c'),'-o',str(binary)],stdout=log,stderr=subprocess.STDOUT,check=True)
 run=subprocess.run([str(binary)],env=dict(os.environ,POKE_DRAW_PROFILE='1',POKE_DRAW_SAMPLE='1'),capture_output=True,text=True,check=True,timeout=30)
 (a.output/(binary.name+'.log')).write_text(run.stdout+run.stderr);results.append(run.stdout)
 if enabled:
  report=json.loads(run.stderr.split('POKE_DRAW_PROFILE ',1)[1]);assert report['valid'] and report['sampled_draws']==40
  assert sum(report['exclusive_ticks'].values())+report['residual_ticks']==report['frame_ticks']
assert results[0]==results[1],results
print(results[0].strip());print('POKE_RENDER_PROFILE_EQ_OK: compiled-out vs sampled, text/affine/window/blend/sprites, pixels and callbacks identical')
