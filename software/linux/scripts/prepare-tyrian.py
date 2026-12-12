#!/usr/bin/env python3
"""Adapt pinned OpenTyrian to fixed SDL VGA and add bounded gameplay checks."""
from pathlib import Path
import shutil
import sys

ROOT=Path(__file__).resolve().parents[1]
source=Path(sys.argv[1]).resolve()
originals=source/'.zcore-originals';originals.mkdir(exist_ok=True)


def replace(text,old,new):
    if text.count(old)!=1: raise SystemExit('Pinned OpenTyrian patch anchor changed: '+old[:70])
    return text.replace(old,new)


def patch(name,transform):
    original=originals/name
    if not original.exists(): shutil.copy2(source/'src'/name,original)
    (source/'src'/name).write_text(transform(original.read_text()))


def main(text):
    text=replace(text,'int main(int argc, char *argv[])\n{',
                 'int main(int argc, char *argv[])\n{\n\tZCore_TyrianArgs(&argc, argv);')
    text=replace(text,'\tJE_paramCheck(argc, argv);',
                 '\tJE_paramCheck(argc, argv);\n\taudio_disabled=true; ignore_joystick=true; has_mouse=false;\n'
                 '\tscaler=0; fullscreen_display=0;\n'
                 '\tkeySettings[0]=SDL_SCANCODE_W; keySettings[1]=SDL_SCANCODE_S;\n'
                 '\tkeySettings[2]=SDL_SCANCODE_A; keySettings[3]=SDL_SCANCODE_D;\n'
                 '\tkeySettings[4]=SDL_SCANCODE_F; keySettings[5]=SDL_SCANCODE_SPACE;\n'
                 '\tkeySettings[6]=SDL_SCANCODE_Z; keySettings[7]=SDL_SCANCODE_X;\n'
                 '\tputs("TYRIAN: WASD move; F fire; Space change fire; Z/X sidekicks; Esc menu; Ctrl-C quit");')
    text=replace(text,'\t\tif (!isNetworkGame && !stoppedDemo)',
                 '\t\tif (!zcore_tyrian_demo && !isNetworkGame && !stoppedDemo)')
    text=replace(text,'\t\t\tif (!titleScreen())',
                 '\t\t\tif (zcore_tyrian_demo) playDemo=true;\n\t\t\telse if (!titleScreen())')
    return '#include "tyrian-runtime.h"\n'+text


def video(text):
    text=replace(text,'SDL_WINDOW_RESIZABLE | SDL_WINDOW_HIDDEN','SDL_WINDOW_FULLSCREEN')
    text=replace(text,'SDL_CreateRenderer(main_window, -1, 0)',
                 'SDL_CreateRenderer(main_window, -1, SDL_RENDERER_SOFTWARE)')
    text=replace(text,'bool init_scaler(unsigned int new_scaler)\n{',
                 'bool init_scaler(unsigned int new_scaler)\n{\n\tif(new_scaler != 0) return false;')
    text=replace(text,'\tcalc_dst_render_rect(src_surface, &dst_rect);',
                 '\tdst_rect = (SDL_Rect){0,0,320,200};')
    text=text.replace('\tSDL_RenderPresent(main_window_renderer);',
                      '\tZCore_TyrianPoll();\n\tSDL_ClearError();\n\tSDL_RenderPresent(main_window_renderer);\n'
                      '\tif(*SDL_GetError()) { fprintf(stderr,"Tyrian VGA: %s\\n",SDL_GetError()); exit(1); }')
    return '#include "tyrian-runtime.h"\n#include <stdio.h>\n'+text


patch('opentyr.c',main)
patch('video.c',video)
patch('tyrian2.c',lambda text: '#include "tyrian-runtime.h"\n'+replace(
    text,'\tJE_starShowVGA();','\tJE_starShowVGA();\n\tZCore_TyrianFrame();'))
patch('keyboard.c',lambda text: '#include "tyrian-runtime.h"\n'+replace(
    text,'void handleSdlEvents(void)\n{','void handleSdlEvents(void)\n{\n\tZCore_TyrianPoll();'))
for name in ('tyrian-runtime.h','tyrian-runtime.c'):
    shutil.copy2(ROOT/'userspace/ports'/name,source/'src'/name)
