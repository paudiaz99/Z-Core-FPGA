#!/usr/bin/env python3
"""Adapt pinned NXEngine-evo to silent SDL software rendering at 320x200."""
from pathlib import Path
import shutil,sys
ROOT=Path(__file__).resolve().parents[1];source=Path(sys.argv[1]).resolve();originals=source/'.zcore-originals';originals.mkdir(exist_ok=True)
def replace(t,old,new):
 if t.count(old)!=1:raise SystemExit('Pinned NXEngine anchor changed: '+old[:60])
 return t.replace(old,new)
def patch(name,fn):
 p=originals/name;p.parent.mkdir(parents=True,exist_ok=True)
 if not p.exists():shutil.copy2(source/'src'/name,p)
 result=fn(p.read_text());target=source/'src'/name
 if target.read_text()!=result:target.write_text(result)
def main(t):
 t=t.replace('#include <SDL_mixer.h>','#include "cave-runtime.h"')
 t=replace(t,'int main(int argc, char *argv[])\n{','int main(int argc, char *argv[])\n{\n  ZCore_CaveArgs(&argc,argv);')
 t=t.replace('SDL_INIT_VIDEO | SDL_INIT_AUDIO','SDL_INIT_VIDEO | SDL_INIT_TIMER')
 t=replace(t,'  settings_load();','  settings_load();\n  settings->resolution=1;settings->fullscreen=true;settings->sound_enabled=false;settings->music_enabled=0;')
 t=replace(t,'  SDL_free(profile_name);','  SDL_free(profile_name);\n  if(zcore_cave_demo){game.setmode(GM_NORMAL);InitNewGame(false);}')
 t=replace(t,'    game.tick();','    game.tick();')
 t=replace(t,'      run_tick();','      ZCore_CavePoll();\n      run_tick();\n      ZCore_CaveFrame();')
 return t
def renderer(t):
 t='#include "../cave-runtime.h"\n'+t
 t=replace(t,'  _current_res = resolution;','  _current_res = 1;')
 start=t.index('bool Renderer::isWindowVisible()');end=t.index('bool Renderer::initVideo()',start)
 t=t[:start]+'bool Renderer::isWindowVisible(){return true;}\n\n'+t[end:]
 t=t.replace('uint32_t window_flags = SDL_WINDOW_SHOWN;','uint32_t window_flags = SDL_WINDOW_FULLSCREEN;')
 t=replace(t,'    _renderer = SDL_CreateRenderer(_window, -1, SDL_RENDERER_ACCELERATED);','    _zcore_canvas = SDL_CreateRGBSurfaceWithFormat(0,320,240,32,SDL_PIXELFORMAT_RGB888);\n    if(_zcore_canvas) _renderer = SDL_CreateSoftwareRenderer(_zcore_canvas);')
 start=t.index('const Graphics::gres_t *Renderer::getResolutions(');end=t.index('int Renderer::getResolutionCount()',start)
 t=t[:start]+'''const Graphics::gres_t *Renderer::getResolutions(bool) {
 static gres_t res[]={{(char*)"---",0,0,0,0,1,false,true},
 {(char*)"320x200",320,200,320,240,1,false,true},{nullptr,0,0,0,0,0,false,false}};
 return res;
}

'''+t[end:]
 t=replace(t,'bool Renderer::setResolution(int r, bool restoreOnFailure)\n{','bool Renderer::setResolution(int r, bool restoreOnFailure)\n{\n  r=1;')
 t=t.replace('  SDL_RenderPresent(_renderer);','''  ZCore_CavePoll();
  SDL_RenderPresent(_renderer);
  if(SDL_BlitScaled(_zcore_canvas,nullptr,SDL_GetWindowSurface(_window),nullptr)<0 || SDL_UpdateWindowSurface(_window)<0){fprintf(stderr,"Cave VGA: %s\\n",SDL_GetError());SDL_Quit();exit(1);}''')
 t=replace(t,'  SDL_DestroyWindow(_window);','  SDL_DestroyRenderer(_renderer);_renderer=nullptr;\n  SDL_FreeSurface(_zcore_canvas);_zcore_canvas=nullptr;\n  SDL_DestroyWindow(_window);')
 return t
def input_(t):
 t='#include "cave-runtime.h"\n'+t
 for key,original,new in [('PREVWPNKEY','a','1'),('NEXTWPNKEY','s','2'),('INVENTORYKEY','q','i'),('MAPSYSTEMKEY','w','m')]:
  import re
  t=re.sub(r'(mappings\['+key+r'\]\.key\s*= )SDLK_'+original,r'\1SDLK_'+new,t)
 t=replace(t,'  while (SDL_PollEvent(&evt))','  ZCore_CavePoll();\n  while (SDL_PollEvent(&evt))')
 t=replace(t,'    switch (evt.type)','''    if(evt.type==SDL_KEYDOWN || evt.type==SDL_KEYUP) {
      switch(evt.key.keysym.sym){case SDLK_w:evt.key.keysym.sym=SDLK_UP;break;case SDLK_s:evt.key.keysym.sym=SDLK_DOWN;break;case SDLK_a:evt.key.keysym.sym=SDLK_LEFT;break;case SDLK_d:evt.key.keysym.sym=SDLK_RIGHT;break;}
    }
    switch (evt.type)''')
 return t
patch('main.cpp',main);patch('graphics/Renderer.cpp',renderer);patch('input.cpp',input_)
patch('ResourceManager.cpp',lambda t: replace(t,'  if (!_mod.empty())\n  {\n    if (localized) _paths.push_back(_data', '  const char *zcore_data = getenv(\"SDL_ZCORE_CAVE_DATA\");\n  if(zcore_data) _data = std::string(zcore_data) + \"/\";\n\n  if (!_mod.empty())\n  {\n    if (localized) _paths.push_back(_data'))
patch('graphics/Renderer.h',lambda t:replace(t,'    SDL_Window *_window = nullptr;','    SDL_Surface *_zcore_canvas = nullptr;\n    SDL_Window *_window = nullptr;'))
patch('sound/SoundManager.h',lambda t:t.replace('#include <SDL_mixer.h>',''))
shutil.copy2(ROOT/'userspace/ports/cave-sound.cpp',source/'src/sound/SoundManager.cpp')
for name in ('cave-runtime.h','cave-runtime.cpp'):shutil.copy2(ROOT/'userspace/ports'/name,source/'src'/name)
