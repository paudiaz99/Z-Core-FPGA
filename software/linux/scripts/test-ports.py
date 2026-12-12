#!/usr/bin/env python3
"""Exercise original engines with the real SDL backend and serial pseudo-terminal.

Requires the native build artifacts described in docs/games.md. The Mage test
uses the assembled RV32 engine through the host-only executor, never a mock.
"""
from pathlib import Path
import argparse,os,pty,signal,subprocess,termios,time,shutil,tarfile
ROOT=Path(__file__).resolve().parents[1];PORTS=ROOT/'build/game-ports';OUT=ROOT/'build/ports-host-tests'
CASES={
 'wolf':('wolf3d-host',OUT/'assets/wolf',['--res','320','200','--joystick','-1','--nograbmouse','--configdir',str(OUT/'wolf-config'),'--nowait','--tedlevel','0'],'WOLF3D:'),
 'tyrian':('opentyrian-host',PORTS,['--data='+str(OUT/'assets/tyrian'),'--no-sound','--no-joystick','--no-xmas','--demo'],'TYRIAN:'),
 'mage':('mage-host',PORTS,['--demo'],'MAGE:'),
 'pop':('prince-host',OUT/'assets/pop',['mute','megahit','1'],'POP:'),
 'cave':('cavestory-host',PORTS,['--demo'],'CAVE:')}
def run(name,mode):
 binary,cwd,args,marker=CASES[name];master,slave=pty.openpty();original=termios.tcgetattr(slave)
 capture=OUT/f'{name}-{mode}.rgb332';capture.write_bytes(b'');logpath=OUT/f'{name}-{mode}.log'
 env=dict(os.environ,SDL_ZCORE_VGA=str(capture),ZCORE_MAGE_ELF=str(PORTS/'mage/mage-test.elf'),
          SDL_ZCORE_CAVE_DATA=str(OUT/'assets/cave/data'),XDG_DATA_HOME=str(OUT/'prefs'),XDG_CONFIG_HOME=str(OUT/'config'))
 limit='32' if name=='mage' else '64' if name=='cave' else '12'
 extra=['--frames',limit] if mode=='bounded' else []
 with logpath.open('w') as log:
  proc=subprocess.Popen([str(PORTS/binary),*args,*extra],cwd=cwd,env=env,stdin=slave,stdout=log,stderr=subprocess.STDOUT)
  try:
   if mode!='bounded':
    deadline=time.monotonic()+30
    while 'first gameplay frame' not in logpath.read_text() and proc.poll() is None and time.monotonic()<deadline:time.sleep(.02)
    assert 'first gameplay frame' in logpath.read_text(),(name,'no gameplay frame')
    # Exercise actual serial events before quitting. Cave's opening script needs
    # a short wait before movement; Mage demo advances its original menus.
    time.sleep(1.5 if name=='cave' else .2)
    for _ in range(6):os.write(master,b'd');time.sleep(.08)
    if mode=='signal':proc.send_signal(signal.SIGTERM)
    else:os.write(master,b'\x03')
   assert proc.wait(timeout=40)==0,(name,mode,logpath.read_text()[-1600:])
   assert termios.tcgetattr(slave)==original,(name,mode,'terminal settings leaked')
  finally:
   if proc.poll() is None:proc.kill();proc.wait()
   os.close(master);os.close(slave)
 text=logpath.read_text();assert marker+' first gameplay frame' in text,(name,text[-1000:])
 assert capture.stat().st_size and capture.stat().st_size%64000==0,(name,'invalid framebuffer')
 if mode=='bounded':
  assert marker+' '+limit+(' frames' if name=='mage' else ' gameplay frames') in text,(name,text[-1000:])
  data=capture.read_bytes();assert len(set(data[-64000:]))>3,(name,'blank frame')
  assert data[:64000]!=data[-64000:],(name,'unchanging engine output')
 # Keep small tests on hosts with limited free storage.
 capture.unlink()
 print(f'{name}: {mode} gameplay, VGA output, exit 0, terminal restored',flush=True)
def run_wrappers(selected=None):
 temporary=OUT/'wrapper-temp';temporary.mkdir(exist_ok=True)
 for name,command,binary,args in [('wolf','wolf3d','wolf3d-host',['--nowait','--tedlevel','0','--frames','3']),
                                 ('tyrian','opentyrian','opentyrian-host',['--demo','--frames','3']),
                                 ('pop','prince','prince-host',['megahit','1','--frames','3']),
                                 ('cave','cavestory','cavestory-host',['--demo','--frames','64'])]:
  if selected is not None and name not in selected:continue
  # Execute the installed launcher logic with host binaries and private paths.
  script=(ROOT/'userspace/ports'/command).read_text().replace('/tmp/zcore-',str(temporary)+'/zcore-')
  script=script.replace('/usr/share/zcore/game-data',str(ROOT/'build/buildroot/target/usr/share/zcore/game-data'))
  script=script.replace('/usr/bin/'+command+'-bin',str(PORTS/binary)).replace('/root/',str(OUT/'wrapper-prefs')+'/')
  wrapper=OUT/('wrapper-'+name);wrapper.write_text(script);wrapper.chmod(0o755)
  capture=OUT/('wrapper-'+name+'.rgb332');capture.write_bytes(b'')
  master,slave=pty.openpty();original=termios.tcgetattr(slave)
  env=dict(os.environ,SDL_ZCORE_VGA=str(capture),XDG_DATA_HOME=str(OUT/'prefs'),XDG_CONFIG_HOME=str(OUT/'config'),SDLPOP_SAVE_PATH=str(OUT/'pop-prefs'))
  with (OUT/('wrapper-'+name+'.log')).open('w') as log:
   proc=subprocess.Popen([str(wrapper),*args],env=env,stdin=slave,stdout=log,stderr=subprocess.STDOUT)
   try:
    assert proc.wait(timeout=40)==0,(name,'wrapper failed')
    assert termios.tcgetattr(slave)==original,(name,'wrapper terminal not restored')
    assert not list(temporary.glob('zcore-*')),(name,'temporary assets remain')
    assert capture.stat().st_size>64000,(name,'wrapper did not draw')
   finally:
    if proc.poll() is None:proc.kill();proc.wait()
    os.close(master);os.close(slave);capture.unlink()
  print(name+': wrapper gameplay, asset cleanup, terminal restore OK',flush=True)
 print('WRAPPER_CLEANUP_OK')
def main():
 parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--wrappers-only',action='store_true');parser.add_argument('--only',choices=list(CASES));args=parser.parse_args()
 selected=[args.only] if args.only else list(CASES)
 OUT.mkdir(parents=True,exist_ok=True);(OUT/'wolf-config').mkdir(exist_ok=True)
 if args.wrappers_only:run_wrappers(selected);return
 for name,(binary,_,_,_) in CASES.items():
  if name not in selected:continue
  if not (PORTS/binary).is_file():raise SystemExit(f'Missing {binary}; see docs/games.md native build commands')
 try:
  for game,archive in [('wolf','wolf3d'),('tyrian','tyrian'),('pop','sdlpop'),('cave','nxengine')]:
   if game not in selected:continue
   target=OUT/'assets'/game;target.mkdir(parents=True,exist_ok=True)
   with tarfile.open(ROOT/'build/buildroot/target/usr/share/zcore/game-data'/f'{archive}.tar.gz') as tar:
    tar.extractall(target,filter='data')
  for name in selected:
   for mode in ('bounded','input','signal'):run(name,mode)
   proc=subprocess.run([str(PORTS/CASES[name][0]),'--frames','0'],env=dict(os.environ,ZCORE_MAGE_ELF=str(PORTS/'mage/mage-test.elf')),stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,timeout=10)
   assert proc.returncode==2,(name,'invalid frame limit')
 finally:shutil.rmtree(OUT/'assets',ignore_errors=True)
 run_wrappers(selected)
 print('PORTS_HOST_OK: '+', '.join(selected)+' engines, VGA, serial quit, signals, cleanup, argument validation')
if __name__=='__main__':main()
