#!/usr/bin/env python3
"""Test the real Emerald host executable with the Z-Core SDL backend.

Build the host executable with POKE_ZCORE and the SDL library from make test-sdl2.
Pass its path with --binary; all saves and captures stay in a temporary folder.
"""
import argparse
import os
from pathlib import Path
import pty
import signal
import subprocess
import tempfile
import termios
import time

ROOT = Path(__file__).resolve().parents[1]

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary', required=True, type=Path)
    args = parser.parse_args()
    binary = args.binary.resolve()
    with tempfile.TemporaryDirectory(prefix='zcore-poke-test-') as temp:
        work = Path(temp)
        adapter = work / 'video-test'
        subprocess.run(['gcc', '-O2', '-Wall', '-Wextra', '-Werror', '-DENABLE_AUDIO=0', '-DZCORE_VGA_TEST=1',
                        '-I' + str(ROOT / 'userspace/include'),
                        '-I' + str(ROOT / 'build/sdl2-host/include'),
                        '-I' + str(ROOT / 'sources/SDL2-2.30.12/include'),
                        str(ROOT / 'tests/poke_video.c'), str(ROOT / 'userspace/ports/poke-runtime.c'),
                        str(ROOT / 'build/sdl2-host/build/.libs/libSDL2.a'), '-lm', '-lpthread',
                        '-o', str(adapter)], check=True)
        frame = work / 'adapter.rgb332'
        frame.touch()
        subprocess.run([str(adapter), str(frame)], check=True)
        for limit in (1, 10):
            result = subprocess.run([str(binary), '--headless', '--frames', str(limit)],
                                    cwd=work, capture_output=True, text=True, timeout=30)
            assert result.returncode == 0, result.stderr
            assert f'POKE: {limit} frames;' in result.stdout, result.stdout
        for mode in ('frames', 'serial', 'signal', 'write-error'):
            capture = work / (mode + '.rgb332')
            capture.touch()
            master, slave = pty.openpty()
            original = termios.tcgetattr(slave)
            env = dict(os.environ, SDL_ZCORE_VGA='/dev/full' if mode == 'write-error' else str(capture))
            with (work / (mode + '.log')).open('w+') as log:
                command = [str(binary), '--press', '0:start']
                if mode == 'frames': command += ['--frames', '120']
                if mode == 'write-error': command += ['--frames', '1']
                process = subprocess.Popen(command, stdin=slave, stdout=log, stderr=subprocess.STDOUT,
                                           cwd=work, env=env)
                try:
                    if mode in ('serial', 'signal'):
                        deadline = time.monotonic() + 20
                        while capture.stat().st_size < 64000 and process.poll() is None:
                            assert time.monotonic() < deadline, 'no frame presented'
                            time.sleep(.02)
                        if mode == 'serial': os.write(master, b'\x03')
                        else: process.send_signal(signal.SIGTERM)
                    assert process.wait(timeout=30) == (1 if mode == 'write-error' else 0)
                    assert termios.tcgetattr(slave) == original, 'terminal was not restored'
                finally:
                    if process.poll() is None: process.kill(); process.wait()
                    os.close(master); os.close(slave)
            if mode == 'write-error':
                assert 'VGA update failed' in (work / (mode + '.log')).read_text()
                print('POKE:', mode, 'passed')
                continue
            data = capture.read_bytes()
            assert len(data) >= 64000 and len(data) % 64000 == 0
            if mode == 'frames':
                assert len(data) == 120 * 64000
                assert len(set(data[-64000:])) > 3, 'blank game frame'
                assert data[:64000] != data[-64000:], 'unchanging game output'
                last = data[-64000:]
                for y in range(200):
                    for x in range(320):
                        if x < 40 or x >= 280 or y < 20 or y >= 180:
                            assert last[y*320+x] == 0, 'nonblack border'
            print('POKE:', mode, 'passed')
        result = subprocess.run([str(binary), '--headless', '--frames', '0'],
                                cwd=work, capture_output=True, timeout=5)
        assert result.returncode == 2
    print('POKE_HOST_OK: completed frames, changing VGA output, input/signals, terminal cleanup')

if __name__ == '__main__':
    main()
