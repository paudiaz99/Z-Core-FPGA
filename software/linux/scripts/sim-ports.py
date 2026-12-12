#!/usr/bin/env python3
"""Validate all installed game ports on the current CPU RTL under Linux."""
from pathlib import Path
import argparse,hashlib,json,os,re,subprocess,time
ROOT=Path(__file__).resolve().parents[1]
from fpga_root import fpga_root
FPGA_SOURCE=fpga_root(ROOT)
def digest(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def cpio_files(path):
 data=path.read_bytes();offset=0;files={}
 while offset<len(data):
  header=data[offset:offset+110]
  if header[:6] not in (b'070701',b'070702'):raise ValueError('invalid cpio header')
  fields=[int(header[6+i*8:14+i*8],16) for i in range(13)]
  size,namesize=fields[6],fields[11];start=offset+110
  name=data[start:start+namesize-1].decode().removeprefix('./')
  start=(start+namesize+3)&~3
  if name=='TRAILER!!!':break
  files[name]=hashlib.sha256(data[start:start+size]).hexdigest()
  offset=(start+size+3)&~3
 return files
def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument('--images',type=Path,default=ROOT/'build/ports-images')
 p.add_argument('--model',type=Path,default=ROOT/'build/linux-sim/Vlinux_sim')
 p.add_argument('--timeout',type=int,default=14400)
 p.add_argument('--prior-run',type=Path,help='reuse successful checks only for identical binaries, wrappers, data and CPU model')
 a=p.parse_args();images=a.images.resolve();model=a.model.resolve();path=images/'manifest.json'
 manifest=json.loads(path.read_text());model_manifest=json.loads((model.parent/'source-manifest.json').read_text())
 for name,sha in manifest['sha256'].items():
  if digest(images/name)!=sha:p.error(f'stale candidate: {name}')
 if digest(model)!=model_manifest['binary_sha256']:p.error('model binary differs from its source manifest')
 for name,sha in model_manifest['source_sha256'].items():
  if digest(ROOT/name)!=sha:p.error(f'stale model source: {name}')
  source_path=(ROOT/name).resolve()
  if source_path.is_relative_to(FPGA_SOURCE) and manifest['fpga_source_sha256'].get(str(source_path.relative_to(FPGA_SOURCE)))!=sha:
   p.error(f'model and FPGA differ: {name}')
 for name,sha in manifest['fpga_source_sha256'].items():
  if digest(FPGA_SOURCE/name)!=sha:p.error(f'stale FPGA source: {name}')
 if len(manifest.get('ports',{}))!=5:p.error('stage the complete ports candidate first')
 manifest['verified_in_simulation']=False
 manifest['games']['simulation_passed']=False
 for record in manifest['ports'].values():record['simulation_passed']=False
 path.write_text(json.dumps(manifest,indent=2)+'\n')
 cases=[('WOLF','wolf3d --nowait --tedlevel 0 --frames 3','WOLF3D: 3 gameplay frames'),
        ('TYRIAN','opentyrian --demo --frames 3','TYRIAN: 3 gameplay frames'),
        ('MAGE','mage-embler --demo --frames 8','MAGE: 8 frames'),
        ('POP','prince megahit 1 --frames 3','POP: 3 gameplay frames'),
        ('CAVE','cavestory --demo --frames 4','CAVE: 4 gameplay frames'),
        ('SNAKE','snake --demo --seed 42 --frames 4','mode=1'),
        ('TETRIS','tetris --demo --seed 42 --frames 4','mode=2')]
 inherited={}
 if a.prior_run:
  previous_dir=a.prior_run.resolve();previous=json.loads((previous_dir/'manifest.json').read_text())
  if previous.get('simulation_model')!=model_manifest:p.error('prior run used a different or unrecorded CPU model')
  if previous['fpga_source_sha256']!=manifest['fpga_source_sha256']:p.error('prior run used a different FPGA')
  for name,sha in previous['sha256'].items():
   if digest(previous_dir/name)!=sha:p.error(f'prior candidate changed: {name}')
  old_files=cpio_files(previous_dir/'rootfs.cpio');new_files=cpio_files(images/'rootfs.cpio')
  prior_log=previous_dir/'simulation.log';prior_output=prior_log.read_text(errors='replace');prior_lines=prior_output.splitlines()
  binaries={'wolf3d':'wolf3d-bin','opentyrian':'opentyrian-bin','mage-embler':'mage-embler','prince':'prince-bin','cavestory':'cavestory-bin'}
  assets={'wolf3d':'wolf3d','opentyrian':'tyrian','prince':'sdlpop','cavestory':'nxengine'}
  for name,command,marker in cases:
   executable=command.split()[0]
   if executable not in binaries or name+'_EXIT=0' not in prior_lines or marker not in prior_output:continue
   paths=['usr/bin/'+binaries[executable]]
   if executable in assets:paths+=['usr/bin/'+executable,'usr/share/zcore/game-data/'+assets[executable]+'.tar.gz']
   if not all(old_files.get(path)==new_files.get(path) and path in new_files for path in paths):continue
   inherited[name]={'command':command,'image_sha256':previous['sha256']['Image'],
                    'log_sha256':digest(prior_log),'files_sha256':{path:new_files[path] for path in paths},
                    'model_sha256':model_manifest['binary_sha256']}
  print('Reusing identical port checks: '+', '.join(inherited),flush=True)
 active_cases=[case for case in cases if case[0] not in inherited]
 commands=['root',"grep -E 'MemTotal|MemFree|MemAvailable' /proc/meminfo"]
 for name,command,_ in active_cases:commands.append(command+'; echo '+name+'_EXIT=$?')
 commands += ["printf 'q\\n' | games; echo GAMES_MENU_EXIT=$?",
              "n=0; for d in /tmp/zcore-*; do [ -e \"$d\" ] && n=$((n+1)); done; echo TEMP_COUNT=$n",
              "grep -E 'MemTotal|MemFree|MemAvailable' /proc/meminfo",'echo PORTS_SIM_DONE']
 command_file=images/'commands.txt';command_file.write_text('\n'.join(commands)+'\n')
 log_path=images/'simulation.log';ok=False
 with log_path.open('w') as log:
  proc=subprocess.Popen([str(model),str(images),'3','24000000000',str(command_file)],stdout=log,stderr=subprocess.STDOUT,
                        env=dict(os.environ,ZCORE_SIM_IDLE_CYCLES='6000000000'))
  try:
   deadline=time.monotonic()+a.timeout
   while time.monotonic()<deadline:
    output=log_path.read_text(errors='replace');lines=output.splitlines()
    ok=all(name+'_EXIT=0' in lines and marker in output for name,_,marker in active_cases)
    ok=ok and 'GAMES_MENU_EXIT=0' in lines and 'PORTS_SIM_DONE\n~ # ' in output
    ok=ok and 'TEMP_COUNT=0' in lines
    failed=any(re.match(r'^(WOLF|TYRIAN|MAGE|POP|CAVE|SNAKE|TETRIS)_EXIT=(?!0$)',line) for line in lines)
    if ok or failed or proc.poll() is not None:break
    time.sleep(.5)
  finally:
   if proc.poll() is None:proc.terminate()
   proc.wait(timeout=10)
 if not ok:raise SystemExit(f'Ports simulation incomplete; see {log_path}')
 for name,sha in manifest['sha256'].items():
  if digest(images/name)!=sha:raise SystemExit(f'{name} changed during simulation')
 manifest['verified_in_simulation']=True;manifest['games']['simulation_passed']=True
 for record in manifest['ports'].values():record['simulation_passed']=True
 manifest['simulation_model']=model_manifest
 manifest['inherited_simulation_checks']=inherited
 manifest['simulation_commands_sha256']=digest(command_file)
 manifest['simulation_meminfo_kb']={name:int(value) for name,value in re.findall(r'^(MemTotal|MemFree|MemAvailable):\s+(\d+) kB',output,re.M)}
 manifest['simulation_checks']='Current RTL Linux boot; '+', '.join(name for name,_,_ in active_cases)+' bounded frames/exits0; games menu exits; POSIX shell temporary-directory count zero; final meminfo'
 if inherited:manifest['simulation_checks']+='; unchanged binary/wrapper/data checks inherited from recorded prior RTL run: '+', '.join(inherited)
 path.write_text(json.dumps(manifest,indent=2)+'\n')
 print('PORTS_RTL_SIM_OK: five ports, Snake/Tetris, launcher, cleanup, shell')
if __name__=='__main__':main()
