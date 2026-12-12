#!/usr/bin/env python3
"""Boot an RV32IMAC bundle on local RTL and exercise compressed userspace."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--images', type=Path, required=True)
    p.add_argument('--variant', choices=('regular', 'poke'), required=True)
    p.add_argument('--model', type=Path, default=ROOT / 'build/linux-sim/Vlinux_sim')
    p.add_argument('--timeout', type=int, default=1800)
    a = p.parse_args()
    images = a.images.resolve()
    model = a.model.resolve()
    manifest_path = images / 'manifest.json'
    manifest = json.loads(manifest_path.read_text())
    model_manifest = json.loads((model.parent / 'source-manifest.json').read_text())
    if manifest.get('isa') != 'rv32imac_zicsr_zifencei':
        p.error('bundle must target RV32IMAC')
    for name, digest in manifest['sha256'].items():
        if sha(images / name) != digest:
            p.error(f'bundle changed: {name}')
    if sha(model) != model_manifest['binary_sha256']:
        p.error('simulator binary changed')
    for name, digest in model_manifest['source_sha256'].items():
        if sha(ROOT / name) != digest:
            p.error(f'simulator source changed: {name}')
    marker = 'RVC_' + a.variant.upper() + '_OK'
    commands = ['root', 'uname -m', 'cat /proc/cpuinfo',
                '/bin/true; echo BUSYBOX_EXIT=$?']
    expected = ['BUSYBOX_EXIT=0']
    if a.variant == 'regular':
        commands += ['sdl-demo --frames 2; echo SDL_EXIT=$?',
                     'snake --demo --seed 42 --frames 4; echo SNAKE_EXIT=$?']
        expected += ['SDL_EXIT=0', 'SNAKE_EXIT=0']
    else:
        commands += ['pokeemerald --headless --no-audio --frames 1; echo POKE_EXIT=$?']
        expected += ['POKE_EXIT=0']
    # Split the marker so UART command echo cannot make the test pass early.
    commands += [f"printf 'RVC_%s_OK\\n' {a.variant.upper()}"]
    command_file = images / 'compressed-commands.txt'
    command_file.write_text('\n'.join(commands) + '\n')
    log_path = images / 'compressed-simulation.log'
    manifest['verified_in_simulation'] = False
    manifest_path.write_text(json.dumps(manifest, indent=2) + '\n')
    with log_path.open('w') as log:
        subprocess.run([str(model), str(images), '3', '8000000000',
                        str(command_file), marker], stdout=log, stderr=subprocess.STDOUT,
                       check=True, timeout=a.timeout,
                       env=dict(os.environ, ZCORE_SIM_IDLE_CYCLES='6000000000'))
    output = log_path.read_text(errors='replace')
    lines = output.splitlines()
    for result in expected:
        if result not in lines:
            raise SystemExit(f'missing {result}; see {log_path}')
    if a.variant == 'poke' and 'POKE: 1 frames;' not in output:
        raise SystemExit(f'Pokémon did not render a frame; see {log_path}')
    for name, digest in manifest['sha256'].items():
        if sha(images / name) != digest:
            raise SystemExit(f'bundle changed during simulation: {name}')
    manifest.update(verified_in_simulation=True, simulation_model=model_manifest,
                    simulation_checks=expected, simulation_log_sha256=sha(log_path))
    manifest_path.write_text(json.dumps(manifest, indent=2) + '\n')
    print(f'{a.variant}: compressed kernel boot, BusyBox and application checks passed: {log_path}')

if __name__ == '__main__':
    main()
