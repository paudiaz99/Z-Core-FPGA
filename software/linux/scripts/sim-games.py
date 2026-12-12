#!/usr/bin/env python3
"""Boot the arcade candidate in RTL and verify the installed game commands."""
from pathlib import Path
import argparse
import hashlib
import json
import os
import re
import subprocess
import time
from fpga_model import validate_model

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--images', type=Path, default=ROOT / 'build/games-images')
    parser.add_argument('--model', type=Path, default=ROOT / 'build/linux-sim/Vlinux_sim')
    parser.add_argument('--timeout', type=int, default=2400)
    args = parser.parse_args()
    try:
        validate_model(args.model)
    except (OSError, KeyError, ValueError) as error:
        parser.error(str(error))
    if args.timeout < 1: parser.error('timeout must be positive')
    images = args.images.resolve()
    path = images / 'manifest.json'
    manifest = json.loads(path.read_text())
    for name, digest in manifest['sha256'].items():
        if hashlib.sha256((images / name).read_bytes()).hexdigest() != digest:
            parser.error(f'{name} does not match the manifest')
    if 'games' not in manifest: parser.error('stage a candidate using make games-images')
    manifest['verified_in_simulation'] = False
    manifest['games']['simulation_passed'] = False
    path.write_text(json.dumps(manifest, indent=2) + '\n')
    commands = images / 'commands.txt'
    commands.write_text('root\narcade --frames 2; echo MENU_EXIT=$?\n'
                        'snake --demo --seed 42 --frames 16; echo SNAKE_EXIT=$?\n'
                        'tetris --demo --seed 42 --frames 16; echo TETRIS_EXIT=$?\n'
                        "grep -E 'MemTotal|MemFree|MemAvailable' /proc/meminfo\necho GAMES_SIM_DONE\n")
    log_path = images / 'simulation.log'
    succeeded = False
    with log_path.open('w') as log:
        env = dict(os.environ)
        env.setdefault('ZCORE_SIM_IDLE_CYCLES', '6000000000')
        process = subprocess.Popen([str(args.model.resolve()), str(images), '3', '8000000000', str(commands)],
                                   stdout=log, stderr=subprocess.STDOUT, env=env)
        try:
            deadline = time.monotonic() + args.timeout
            while time.monotonic() < deadline:
                output = log_path.read_text(errors='replace')
                lines = output.splitlines()
                results = re.findall(r'^ARCADE: (\d+) frames .*mode=(\d+) snake=(\d+),(\d+) score=\d+ tetris=.*score=(\d+) paused=0$',output,re.M)
                succeeded = (all(marker in lines for marker in ('MENU_EXIT=0','SNAKE_EXIT=0','TETRIS_EXIT=0','GAMES_SIM_DONE'))
                             and lines.count('ARCADE: first VGA frame written') == 3
                             and len(results) == 3 and results[0][:2] == ('2','0')
                             and results[1][:2] == ('16','1') and results[1][2:4] != ('15','10')
                             and results[2][:2] == ('16','2') and int(results[2][4]) > 0
                             and 'GAMES_SIM_DONE\n~ # ' in output)
                failed = any(line.startswith(('MENU_EXIT=','SNAKE_EXIT=','TETRIS_EXIT=')) and not line.endswith('=0') for line in lines)
                if succeeded or failed or process.poll() is not None: break
                time.sleep(.2)
        finally:
            if process.poll() is None: process.terminate()
            process.wait(timeout=10)
    if not succeeded: raise SystemExit(f'Games simulation incomplete; see {log_path}')
    for name, digest in manifest['sha256'].items():
        if hashlib.sha256((images / name).read_bytes()).hexdigest() != digest:
            raise SystemExit(f'{name} changed during simulation')
    manifest['verified_in_simulation'] = True
    manifest['games']['simulation_passed'] = True
    manifest['games']['simulation_meminfo_kb'] = {
        name: int(value) for name,value in re.findall(r'^(MemTotal|MemFree|MemAvailable):\s+(\d+) kB',output,re.M)
    }
    manifest['simulation_checks'] = 'RTL Linux boot/root login; arcade menu 2 frames, snake/tetris demo 16 frames with evolving game state; all three VGA writes and exits 0; shell and meminfo after games'
    path.write_text(json.dumps(manifest, indent=2) + '\n')
    print('GAMES_RTL_SIM_OK: launcher, Snake/Tetris game updates, VGA writes, exits 0, return to shell')


if __name__ == '__main__':
    main()
