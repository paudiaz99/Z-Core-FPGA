#!/usr/bin/env python3
"""Adapt pinned SDLPoP to the fixed silent VGA platform."""
from pathlib import Path
import shutil,sys
ROOT=Path(__file__).resolve().parents[1];source=Path(sys.argv[1]).resolve()
originals=source/'.zcore-originals';originals.mkdir(exist_ok=True)
def replace(text,old,new):
 if text.count(old)!=1:raise SystemExit('Pinned SDLPoP anchor changed: '+old[:60])
 return text.replace(old,new)
def patch(name,fn):
 p=originals/name
 if not p.exists():shutil.copy2(source/'src'/name,p)
 (source/'src'/name).write_text(fn(p.read_text()))
def main(t):return replace(t,'\tg_argc = argc;','\tZCore_PopArgs(&argc, argv);\n\tg_argc = argc;').replace('#include "common.h"','#include "common.h"\n#include "pop-runtime.h"')
def game(t):
 t=t.replace('#include "common.h"','#include "common.h"\n#include "pop-runtime.h"')
 t=replace(t,'\tif (check_param("mute")) is_sound_on = 0;','\tis_sound_on=0; enable_music=0; digi_unavailable=1;')
 t=replace(t,'void load_all_sounds() {','void load_all_sounds() {\n\treturn; // Silent board has no audio device or loaded sound resources.\n')
 return replace(t,'\tplay_next_sound();\n\t// Note: texts', '\tZCore_PopFrame();\n\tplay_next_sound();\n\t// Note: texts')
def video(t):
 t=t.replace('#include "common.h"','#include "common.h"\n#include "pop-runtime.h"')
 t=replace(t,'void set_gr_mode(byte grmode) {','void set_gr_mode(byte grmode) {\n\tpop_window_width=320;pop_window_height=200;start_fullscreen=1;\n\tuse_hardware_acceleration=0;use_correct_aspect_ratio=0;use_integer_scaling=0;scaling_type=0;enable_controller_rumble=0;')
 t=t.replace(' | SDL_INIT_GAMECONTROLLER','').replace('flags |= SDL_WINDOW_RESIZABLE;','flags |= SDL_WINDOW_FULLSCREEN;')
 t=replace(t,'\tSDL_RenderPresent(renderer_);','\tZCore_PopPoll();SDL_ClearError();\n\tSDL_RenderPresent(renderer_);\n\tif(*SDL_GetError()){sdlperror("POP VGA");quit(1);}')
 t=replace(t,'\twhile (SDL_PollEvent(&event) == 1) {','\tZCore_PopPoll();\n\twhile (SDL_PollEvent(&event) == 1) {\n\t\tZCore_PopKey(&event);')
 return t
patch('main.c',main);patch('seg000.c',game);patch('seg009.c',video)
patch('types.h',lambda t:t.replace('<SDL2/SDL.h>','<SDL.h>').replace('<SDL2/SDL_image.h>','<SDL_image.h>'))
for name in ('pop-runtime.h','pop-runtime.c'):shutil.copy2(ROOT/'userspace/ports'/name,source/'src'/name)
