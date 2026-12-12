#!/usr/bin/env python3
"""Install the Z-Core backend into the pinned SDL2 source tree."""
from pathlib import Path
import argparse
import re
import shutil

ROOT = Path(__file__).resolve().parents[1]


def prepare(source):
    backend = source / 'src/video/zcore'
    backend.mkdir(exist_ok=True)
    shutil.copy2(ROOT / 'userspace/sdl2/SDL_zcorevideo.c', backend)
    shutil.copy2(ROOT / 'userspace/include/zcore_lcd.h', backend)
    shutil.copy2(ROOT / 'userspace/include/zcore_touch_input.h', backend)
    shutil.copy2(ROOT / 'userspace/sdl2/zcore_evdev.h', backend)
    for name in ('configure.ac', 'configure'):
        path = source / name
        text = path.read_text()
        if 'CheckZCoreVideo()' in text:
            continue
        match = re.search(r'CheckDummyVideo\(\)\n\{.*?\n\}', text, re.S)
        if not match:
            raise ValueError(f'{path}: unsupported SDL2 configure layout')
        function = match.group().replace('CheckDummyVideo', 'CheckZCoreVideo')
        function = function.replace('DUMMY', 'ZCORE').replace('dummy', 'zcore')
        function = function.replace('enable_video_zcore=yes', 'enable_video_zcore=no')
        function = function.replace('[default=yes]', '[default=no]')
        text = text[:match.start()] + function + '\n\n' + text[match.start():]
        text = text.replace('        CheckDummyVideo\n', '        CheckZCoreVideo\n        CheckDummyVideo\n')
        if name == 'configure':
            text = text.replace('enable_video_dummy\n', 'enable_video_zcore\nenable_video_dummy\n', 1)
            text = text.replace('  --enable-video-dummy',
                                '  --enable-video-zcore    use Z-Core VGA video driver [default=no]\n  --enable-video-dummy', 1)
        path.write_text(text)
    changes = {
        'src/dynapi/SDL_dynapi.h': ('#ifdef __APPLE__',
                                  '#include "SDL_config.h"\n#ifdef SDL_VIDEO_DRIVER_ZCORE\n#define SDL_DYNAMIC_API 0\n#endif\n\n#ifdef __APPLE__'),
        'include/SDL_config.h.in': ('#undef SDL_VIDEO_DRIVER_DUMMY',
                                  '#undef SDL_VIDEO_DRIVER_ZCORE\n#undef SDL_VIDEO_DRIVER_DUMMY'),
        'src/video/SDL_sysvideo.h': ('extern VideoBootStrap DUMMY_bootstrap;',
                                   'extern VideoBootStrap ZCORE_bootstrap;\nextern VideoBootStrap DUMMY_bootstrap;'),
        'src/video/SDL_video.c': ('static VideoBootStrap *bootstrap[] = {',
                                'static VideoBootStrap *bootstrap[] = {\n#ifdef SDL_VIDEO_DRIVER_ZCORE\n    &ZCORE_bootstrap,\n#endif'),
    }
    for name, (old, new) in changes.items():
        path = source / name
        text = path.read_text()
        if new in text:
            continue
        if text.count(old) != 1:
            raise ValueError(f'{path}: unsupported SDL2 source layout')
        path.write_text(text.replace(old, new))
    path = source / 'src/video/SDL_video.c'
    text = path.read_text()
    old = '#include <dlfcn.h>'
    new = '#ifdef HAVE_DLOPEN\n#include <dlfcn.h>\n#endif'
    if new not in text:
        if text.count(old) != 1:
            raise ValueError(f'{path}: unsupported dlfcn include layout')
        path.write_text(text.replace(old, new))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    prepare(parser.parse_args().source)
