#!/usr/bin/env python3
"""Test arcade rules and real SDL/VGA/serial integration on the host."""
from pathlib import Path
import os
import pty
import re
import signal
import subprocess
import termios
import time

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'build/arcade-host'


def run_case(name, arguments, actions=(), expected=0, binary='arcade',
             marker='ARCADE: first VGA frame written'):
    master, slave = pty.openpty()
    original = termios.tcgetattr(slave)
    pixels = OUT / (name + '.rgb332')
    pixels.write_bytes(b'')
    env = dict(os.environ, SDL_ZCORE_VGA='/dev/full' if expected else str(pixels))
    with (OUT / (name + '.log')).open('w') as log:
        process = subprocess.Popen([str(OUT / binary), *arguments], stdin=slave,
                                   stdout=log, stderr=subprocess.STDOUT, env=env)
        try:
            if actions:
                deadline = time.monotonic() + 5
                while not pixels.stat().st_size and process.poll() is None and time.monotonic() < deadline:
                    time.sleep(.01)
                assert pixels.stat().st_size, 'no first frame'
                for delay, data in actions:
                    time.sleep(delay)
                    if isinstance(data, int): process.send_signal(data)
                    else: os.write(master, data)
            assert process.wait(timeout=10) == expected, name
            assert termios.tcgetattr(slave) == original, ('terminal not restored', name)
        finally:
            if process.poll() is None: process.kill(); process.wait()
            os.close(master); os.close(slave)
    content = (OUT / (name + '.log')).read_text()
    if not expected:
        assert marker in content, name
        assert pixels.stat().st_size % 64000 == 0, name
    return content, pixels


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    logic = ROOT / 'userspace/arcade/logic.c'
    include = '-I' + str(ROOT / 'userspace/arcade')
    subprocess.run(['gcc', '-O1', '-g', '-Wall', '-Wextra', '-Werror',
                    '-fsanitize=address,undefined', include, str(ROOT / 'tests/arcade_logic.c'),
                    str(logic), '-o', str(OUT / 'logic-tests')], check=True)
    subprocess.run([str(OUT / 'logic-tests')], check=True, timeout=20)
    library = ROOT / 'build/sdl2-host/build/.libs/libSDL2.a'
    # Rebuild the dependency so a backend edit cannot silently test stale SDL.
    subprocess.run(['python3', str(ROOT / 'scripts/test-sdl2.py')], check=True)
    subprocess.run(['gcc', '-O2', '-g', '-Wall', '-Wextra', '-Werror',
                    '-I' + str(ROOT / 'build/sdl2-host/include'),
                    '-I' + str(ROOT / 'sources/SDL2-2.30.12/include'),
                    str(ROOT / 'userspace/arcade/arcade.c'), str(logic), str(library),
                    '-lm', '-lpthread', '-o', str(OUT / 'arcade')], check=True)
    for mode in ('menu', 'snake', 'tetris'):
        args = [] if mode == 'menu' else [mode]
        _, pixels = run_case(mode, [*args, '--frames', '3', '--seed', '42'])
        assert pixels.stat().st_size == 3 * 64000
    # Actual games evolve and draw changing frames, rather than just init screens.
    for mode in ('snake', 'tetris'):
        content, pixels = run_case(mode + '-demo', [mode, '--demo', '--frames', '30', '--seed', '42'])
        data = pixels.read_bytes()
        assert data[:64000] != data[-64000:], mode
        assert ('snake=15,10' not in content) if mode == 'snake' else ('score=0 paused=' not in content)
    content, _ = run_case('snake-input', ['snake', '--seed', '42'],
                          [(0, b'w'), (.45, b'p'), (.2, b'q')])
    match = re.search(r'snake=(\d+),(\d+).*paused=1', content)
    assert match and int(match[2]) < 10, content
    content, _ = run_case('tetris-input', ['tetris', '--seed', '42'],
                          [(0, b'a'), (.1, b'w'), (.1, b' '), (.1, b'p'), (.2, b'q')])
    match = re.search(r'tetris=.*score=(\d+) paused=1', content)
    assert match and int(match[1]) > 0, content
    # Launch a game, return to menu, launch the other, quit with raw Ctrl-C.
    content, _ = run_case('launcher', [], [(0, b'1'), (.1, b'q'), (.15, b'2'), (.1, b'\x03')])
    assert 'selected snake' in content and 'selected tetris' in content, content
    run_case('signal', ['snake'], [(.1, signal.SIGTERM)])
    run_case('write-error', ['tetris'], expected=1)
    invalid = subprocess.run([str(OUT / 'arcade'), '--frames', '0'],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    assert invalid.returncode == 2, 'invalid frame limit'
    print('ARCADE_SDL_OK: menu/games, moving frames, serial play/pause/quit, relaunch, signal/error cleanup')
    test_2048(library)


def test_2048(library):
    src = ROOT / 'userspace/2048'
    subprocess.run(['gcc', '-O1', '-g', '-Wall', '-Wextra', '-Werror', '-fsanitize=address,undefined',
                    '-I' + str(src), str(ROOT / 'tests/game2048_logic.c'), str(src / 'logic.c'),
                    '-o', str(OUT / 'g2048-logic-tests')], check=True)
    subprocess.run([str(OUT / 'g2048-logic-tests')], check=True, timeout=60)
    subprocess.run(['gcc', '-O2', '-g', '-Wall', '-Wextra', '-Werror',
                    '-I' + str(ROOT / 'build/sdl2-host/include'),
                    '-I' + str(ROOT / 'sources/SDL2-2.30.12/include'), '-I' + str(src),
                    str(src / 'game2048.c'), str(src / 'logic.c'), str(library),
                    '-lm', '-lpthread', '-o', str(OUT / '2048')], check=True)
    case = dict(binary='2048', marker='2048: first frame written')
    # VGA fallback (no LCD on the host): 320x200 RGB332 frames.
    _, pixels = run_case('2048-frames', ['--frames', '3', '--seed', '7'], **case)
    assert pixels.stat().st_size == 3 * 64000
    content, pixels = run_case('2048-demo', ['--demo', '--frames', '40', '--seed', '7'], **case)
    data = pixels.read_bytes()
    assert data[:64000] != data[-64000:] and '2048: score=' in content and '320x200' in content
    content, _ = run_case('2048-input', ['--seed', '7'],
                          [(0, b'a'), (.15, b'w'), (.15, b'd'), (.15, b's'), (.15, b'r'), (.2, b'q')], **case)
    moves = [int(m) for m in __import__('re').findall(r'moves=(\d+)', content)]
    assert moves and max(moves) >= 2, content
    run_case('2048-signal', ['--seed', '7'], [(.1, signal.SIGTERM)], **case)
    run_case('2048-write-error', ['--seed', '7'], expected=1, **case)
    invalid = subprocess.run([str(OUT / '2048'), '--frames', '0'],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    assert invalid.returncode == 2, 'invalid frame limit'
    print('G2048_SDL_OK: logic, VGA fallback frames, demo play, serial moves/restart/quit, signal/error cleanup')


if __name__ == '__main__':
    main()
