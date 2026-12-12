#!/usr/bin/env python3
"""Adapt pinned SuDokuL to the Z-Core SDL2 stack (320x240 LCD, no audio)."""
from pathlib import Path
import re
import shutil
import sys

source = Path(sys.argv[1]).resolve() / 'SuDokuLVS2019/src'
originals = source.parent / '.zcore-originals'
originals.mkdir(exist_ok=True)


def replace(text, old, new):
    if text.count(old) != 1:
        raise SystemExit('Pinned SuDokuL patch anchor changed: ' + old[:70])
    return text.replace(old, new)


def patch(name, transform):
    original = originals / name
    if not original.exists():
        shutil.copy2(source / name, original)
    (source / name).write_text(transform(original.read_text()))


def main(text):
    # Only the subsystems this SDL build has; audio/joystick init would fail.
    text = replace(text, 'SDL_INIT_TIMER|SDL_INIT_AUDIO|SDL_INIT_VIDEO|SDL_INIT_JOYSTICK|SDL_INIT_GAMECONTROLLER|SDL_INIT_EVENTS',
                   'SDL_INIT_TIMER|SDL_INIT_VIDEO|SDL_INIT_EVENTS')
    text = replace(text,
                   'gameWidth, gameHeight, SDL_WINDOW_RESIZABLE);\n'
                   '\trenderer = SDL_CreateRenderer(window, -1, SDL_RENDERER_ACCELERATED | SDL_RENDERER_PRESENTVSYNC);',
                   'gameWidth, gameHeight, 0);\n'
                   '\trenderer = SDL_CreateRenderer(window, -1, SDL_RENDERER_SOFTWARE);\n'
                   '\tif (!window || !renderer) { SDL_Log("SuDokuL: %s", SDL_GetError()); return 1; }')
    # Music and the coin sound are not linked; the mixer shim accepts NULL.
    text, n = re.subn(r'Mix_Load(MUS|WAV)_RW\(SDL_RWFromConstMem\(\w+, \w+\), 1\)', 'NULL', text)
    if n != 9:
        raise SystemExit(f'Pinned SuDokuL music anchors changed: {n}')
    text = replace(text, '#include "include_music.h"\n', '')
    text = replace(text, '#include "include_sfx.h"\n', '')
    return text


def shared_h(text):
    return replace(text, '#elif defined(SDL1)\n#define SYSTEM_WIDTH  640',
                   '#elif defined(ZCORE)\n#define SYSTEM_WIDTH  320\n#define SYSTEM_HEIGHT 240\n'
                   '#elif defined(SDL1)\n#define SYSTEM_WIDTH  640')


def shared_cpp(text):
    # /usr/bin is not the place for settings and saves; use $HOME like XDG.
    return replace(text, '#elif defined(LINUX)\n\trootDir = getExeDirectory() + "/";',
                   '#elif defined(ZCORE)\n\trootDir = string(getenv("HOME") ? getenv("HOME") : "/root") + "/.local/share/.sudokul/";\n'
                   '#elif defined(LINUX)\n\trootDir = getExeDirectory() + "/";')


patch('main.cpp', main)
patch('shared.h', shared_h)
patch('shared.cpp', shared_cpp)
