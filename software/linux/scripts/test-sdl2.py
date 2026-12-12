#!/usr/bin/env python3
"""Build native SDL2 with the real Z-Core backend and test without hardware."""
from pathlib import Path
import hashlib
import os
import pty
import signal
import subprocess
import termios
import time

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'sources/SDL2-2.30.12'
OUT = ROOT / 'build/sdl2-host'


def run(command, **kwargs):
    subprocess.run(command, check=True, **kwargs)


def main():
    archive = ROOT / 'sources/SDL2-2.30.12.tar.gz'
    if not archive.exists() or hashlib.sha256(archive.read_bytes()).hexdigest() != 'ac356ea55e8b9dd0b2d1fa27da40ef7e238267ccf9324704850d5d47375b48ea':
        raise SystemExit('Run make fetch to obtain the pinned SDL2 archive first')
    run(['python3', str(ROOT / 'scripts/prepare-sdl2.py'), str(SOURCE)])
    OUT.mkdir(parents=True, exist_ok=True)
    # Use exactly the board package feature selection for the native build.
    package = (ROOT / 'package/zcore-sdl2/zcore-sdl2.mk').read_text()
    options = package.split('ZCORE_SDL2_CONF_OPTS = ', 1)[1].split('\n\n', 1)[0].replace('\\\n', ' ').split()
    with (OUT / 'configure.log').open('w') as log:
        run([str(SOURCE / 'configure'), *options, 'CFLAGS=-O2 -g'], cwd=OUT, stdout=log, stderr=subprocess.STDOUT)
    with (OUT / 'build.log').open('w') as log:
        run(['make', '-j4'], cwd=OUT, stdout=log, stderr=subprocess.STDOUT)
    for name, path in [('backend-tests', ROOT / 'tests/sdl2_backend.c'), ('sdl-demo', ROOT / 'userspace/sdl-demo.c')]:
        run(['gcc', '-O2', '-g', '-Wall', '-Wextra', '-Werror', '-I' + str(OUT / 'include'),
             '-I' + str(SOURCE / 'include'), str(path), str(OUT / 'build/.libs/libSDL2.a'),
             '-lm', '-lpthread', '-o', str(OUT / name)])
    run(['gcc', '-O2', '-g', '-Wall', '-Wextra', '-Werror',
         '-I' + str(ROOT / 'userspace/include'), '-I' + str(OUT / 'include'),
         '-I' + str(SOURCE / 'include'), '-DENABLE_AUDIO=0', str(ROOT / 'tests/sdl2_lcd.c'),
         str(ROOT / 'userspace/ports/poke-runtime.c'),
         str(OUT / 'build/.libs/libSDL2.a'), '-Wl,--wrap=open,--wrap=ioctl',
         '-lm', '-lpthread', '-o', str(OUT / 'lcd-tests')])
    run([str(OUT / 'lcd-tests')], timeout=20)
    run(['gcc', '-O2', '-Wall', '-Wextra', '-Werror',
         '-I' + str(ROOT / 'userspace/include'), '-I' + str(OUT / 'include'),
         '-I' + str(SOURCE / 'include'), str(ROOT / 'tests/mage_lcd.c'),
         str(OUT / 'build/.libs/libSDL2.a'), '-Wl,--wrap=open,--wrap=ioctl',
         '-lm', '-lpthread', '-o', str(OUT / 'mage-lcd-tests')])
    run([str(OUT / 'mage-lcd-tests')], timeout=20)
    run([str(OUT / 'backend-tests')], timeout=20)
    run(['gcc', '-O2', '-g', '-Wall', '-Wextra', '-Werror',
         '-I' + str(OUT / 'include'), '-I' + str(SOURCE / 'include'),
         str(ROOT / 'tests/sdl2_touch.c'), str(OUT / 'build/.libs/libSDL2.a'),
         '-Wl,--wrap=open,--wrap=ioctl', '-lm', '-lpthread', '-o', str(OUT / 'touch-tests')])
    run([str(OUT / 'touch-tests')], timeout=20)
    for mode in ('frames', 'quit', 'signal', 'write-error'):
        master, slave = pty.openpty()
        original = termios.tcgetattr(slave)
        frames = OUT / ('test-' + mode + '.rgb332')
        frames.write_bytes(b'')
        env = dict(os.environ, SDL_ZCORE_VGA='/dev/full' if mode == 'write-error' else str(frames))
        command = [str(OUT / 'sdl-demo')]
        if mode == 'frames': command += ['--frames', '3']
        with (OUT / ('test-' + mode + '.log')).open('w') as log:
            process = subprocess.Popen(command, stdin=slave, stdout=log, stderr=subprocess.STDOUT, env=env)
            try:
                if mode in ('quit', 'signal'):
                    deadline = time.monotonic() + 5
                    while frames.stat().st_size == 0 and process.poll() is None and time.monotonic() < deadline:
                        time.sleep(0.01)
                    if frames.stat().st_size == 0: raise AssertionError('demo did not render')
                    if mode == 'quit':
                        os.write(master, b'd')
                        time.sleep(0.15)
                        os.write(master, b'q')
                    else:
                        process.send_signal(signal.SIGTERM)
                result = process.wait(timeout=5)
                assert result == (1 if mode == 'write-error' else 0), (mode, result)
                assert termios.tcgetattr(slave) == original, ('terminal not restored', mode)
            finally:
                if process.poll() is None:
                    process.kill()
                    process.wait()
                os.close(master)
                os.close(slave)
        if mode == 'frames': assert frames.stat().st_size == 3 * 64000
        if mode == 'quit':
            import re
            match = re.search(r'sprite at (\d+),(\d+)', (OUT / 'test-quit.log').read_text())
            assert match and int(match[1]) > 152, 'serial input did not move the sprite'
    print('SDL_DEMO_TESTS_OK: bounded frames, serial movement/quit, SIGTERM, VGA failure, terminal restoration')


if __name__ == '__main__':
    main()
