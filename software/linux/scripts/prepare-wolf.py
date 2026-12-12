#!/usr/bin/env python3
"""Adapt pinned Wolf4SDL to fixed VGA, silent audio and terminal controls."""
from pathlib import Path
import shutil
import sys

ROOT = Path(__file__).resolve().parents[1]
source = Path(sys.argv[1]).resolve()
originals = source / '.zcore-originals'
originals.mkdir(exist_ok=True)


def patch(name, transform):
    original = originals / name
    if not original.exists(): shutil.copy2(source / name, original)
    text = transform(original.read_text())
    (source / name).write_text(text)


def replace(text, old, new):
    if text.count(old) != 1: raise SystemExit('Pinned Wolf4SDL patch anchor changed: ' + old[:60])
    return text.replace(old, new)


def main(text):
    text = replace(text, '    CheckParameters(argc, argv);',
                   '    ZCore_WolfArgs(&argc, argv);\n    CheckParameters(argc, argv);')
    text = replace(text, 'SDL_INIT_VIDEO | SDL_INIT_AUDIO | SDL_INIT_JOYSTICK',
                   'SDL_INIT_VIDEO | SDL_INIT_TIMER')
    text = replace(text, '    ReadConfig ();',
                   '    ReadConfig ();\n    dirscan[0]=sc_W; dirscan[1]=sc_D; dirscan[2]=sc_S; dirscan[3]=sc_A;\n'
                   '    buttonscan[0]=sc_F; buttonscan[1]=sc_Z; buttonscan[2]=sc_R; buttonscan[3]=sc_E;\n'
                   '    mouseenabled=false; joystickenabled=false;\n'
                   '    puts("WOLF3D: WASD move/turn; F fire; E open; Z strafe; R run; Esc menu; Ctrl-C quit");')
    return '#include "wolf-runtime.h"\n' + text


def video(text):
    text = replace(text, 'boolean fullscreen = false;', 'boolean fullscreen = true;')
    text = replace(text, 'boolean aspect = true;', 'boolean aspect = false;')
    text = replace(text, 'unsigned screenWidth = 640;', 'unsigned screenWidth = 320;')
    text = replace(text, 'unsigned screenHeight = 400;', 'unsigned screenHeight = 200;')
    text = replace(text, 'SDL_WINDOW_ALLOW_HIGHDPI | SDL_WINDOW_RESIZABLE |\n                              (fullscreen ? SDL_WINDOW_FULLSCREEN_DESKTOP : 0)',
                   'SDL_WINDOW_FULLSCREEN')
    text = replace(text, 'SDL_RENDERER_PRESENTVSYNC', 'SDL_RENDERER_SOFTWARE')
    start = text.index('void VL_Flip()')
    end = text.index('\n//===========================================================================', start)
    text = text[:start] + '''void VL_Flip()
{
    ZCore_WolfPoll();
    if (SDL_UpdateTexture(texture, NULL, screen->pixels, screen->pitch) < 0 ||
        SDL_RenderClear(renderer) < 0 || SDL_RenderCopy(renderer, texture, NULL, NULL) < 0)
        Quit("Wolf VGA: %s", SDL_GetError());
    SDL_ClearError();
    SDL_RenderPresent(renderer);
    if (*SDL_GetError()) Quit("Wolf VGA: %s", SDL_GetError());
}
''' + text[end:]
    return '#include "wolf-runtime.h"\n' + text


def draw(text):
    # Count actual 3D game frames, after successful presentation (including fizzle-in).
    start = text.index('void    ThreeDRefresh (void)\n{')
    before, body = text[:start], text[start:]
    depth, close = 0, None
    for i in range(body.index('{'), len(body)):
        if body[i] == '{': depth += 1
        elif body[i] == '}':
            depth -= 1
            if depth == 0: close = i; break
    if close is None: raise SystemExit('Cannot find ThreeDRefresh body')
    return '#include "wolf-runtime.h"\n' + before + body[:close] + '    ZCore_WolfFrame();\n' + body[close:]


patch('wl_main.cpp', main)
patch('id_vl.cpp', video)
patch('wl_draw.cpp', draw)
patch('id_in.cpp', lambda text: '#include "wolf-runtime.h"\n' + replace(
    text, 'void IN_ProcessEvents()\n{', 'void IN_ProcessEvents()\n{\n    ZCore_WolfPoll();'))
patch('id_sd.h', lambda text: '#define MIX_CHANNELS 8 /* silent Z-Core sound slots */\n' + text)
patch('wl_game.cpp', lambda text: replace(text, '#include <SDL_mixer.h>',
                                         '/* Z-Core: audio is disabled; no mixer dependency. */'))
for name in ('wolf-runtime.h', 'wolf-runtime.cpp'):
    shutil.copy2(ROOT / 'userspace/ports' / name, source / name)
shutil.copy2(ROOT / 'userspace/ports/wolf-sound.cpp', source / 'id_sd.cpp')
