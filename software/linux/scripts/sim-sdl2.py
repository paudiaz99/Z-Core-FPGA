#!/usr/bin/env python3
"""Run the SDL candidate on a built RTL model and require successful demo exits."""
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
    parser.add_argument('--images', type=Path, default=ROOT / 'build/sdl2-images')
    parser.add_argument('--model', type=Path, default=ROOT / 'build/linux-sim/Vlinux_sim')
    parser.add_argument('--timeout', type=int, default=1800, help='wall-clock timeout in seconds')
    args = parser.parse_args()
    try:
        validate_model(args.model)
    except (OSError, KeyError, ValueError) as error:
        parser.error(str(error))
    images = args.images.resolve()
    if args.timeout < 1: parser.error('timeout must be positive')
    manifest_path = images / 'manifest.json'
    manifest = json.loads(manifest_path.read_text())
    for name, digest in manifest['sha256'].items():
        if hashlib.sha256((images / name).read_bytes()).hexdigest() != digest:
            parser.error(f'{name} does not match candidate manifest')
    manifest['verified_in_simulation'] = False
    manifest['simulation_checks'] = 'SDL candidate simulation pending'
    manifest_path.write_text(json.dumps(manifest, indent=2) + '\n')
    commands = images / 'commands.txt'
    commands.write_text('root\nsdl-demo --frames 3; echo SDL_RUN1_EXIT=$?\n'
                        'sdl-demo --frames 2; echo SDL_RUN2_EXIT=$?\necho SDL_SIM_DONE\n')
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
                succeeded = (all(marker in lines for marker in ('SDL_RUN1_EXIT=0', 'SDL_RUN2_EXIT=0', 'SDL_SIM_DONE'))
                             and lines.count('SDL: first VGA frame written') == 2
                             and re.search(r'^SDL: 3 frames in ', output, re.M)
                             and re.search(r'^SDL: 2 frames in ', output, re.M)
                             and 'SDL_SIM_DONE\n~ # ' in output)
                failed = any(line.startswith(('SDL_RUN1_EXIT=', 'SDL_RUN2_EXIT=')) and not line.endswith('=0')
                             for line in lines)
                if succeeded or failed or process.poll() is not None:
                    break
                time.sleep(0.2)
        finally:
            if process.poll() is None:
                # Guest programs have exited; stop the otherwise-idle model.
                process.terminate()
            process.wait(timeout=10)
    if not succeeded:
        raise SystemExit(f'SDL simulation did not complete both checks; see {log_path}')
    for name, digest in manifest['sha256'].items():
        if hashlib.sha256((images / name).read_bytes()).hexdigest() != digest:
            raise SystemExit(f'{name} changed during simulation')
    manifest['verified_in_simulation'] = True
    manifest['simulation_checks'] = 'RTL Linux boot/root login; sdl-demo --frames 3 and --frames 2, both first VGA writes, exit 0 and return to shell; model stopped after guest completion'
    manifest['sdl2']['simulation_passed'] = True
    manifest_path.write_text(json.dumps(manifest, indent=2) + '\n')
    print('SDL_RTL_SIM_OK: two launches, 3/2 frames, exit 0, return to shell')


if __name__ == '__main__':
    main()
