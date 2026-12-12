#!/usr/bin/env python3
"""Adapt a pinned pokeemerald-sdl2pc checkout to build for Z-Core RV32 Linux.

The port adaptations are idempotent and anchor-checked:

  1. The Makefile gains a `linux-rv32` target and configurable RISCV_* toolchain
     variables.  The existing `linux`, `winwsl` and `rom` targets are untouched.
  2. src/platform/sdl2.c is taught to call the Z-Core runtime adapter
     (userspace/ports/poke-runtime.{c,h}) so the same tree can run headless,
     bounded and against the static Z-Core SDL2 backend. Default-off
     phase profiling (POKE_PROFILE=1) is supplied by the same port templates.
  3. Both renderers use signed descending counters, including on targets where
     plain char is unsigned. Audio assets are trimmed for the silent target.

Run it against the extracted source directory, e.g.

    python3 scripts/prepare-poke.py games/pokeemerald-sdl2pc
"""
from pathlib import Path
import argparse
import shutil
import sys

ROOT = Path(__file__).resolve().parents[1]


def replace(text, old, new, where):
    # Idempotent: if this edit has already been applied its result is present
    # verbatim, so there is nothing left to do.  Otherwise the original anchor
    # must occur exactly once.
    if new in text:
        return text
    if text.count(old) != 1:
        raise SystemExit(f'{where}: expected exactly one anchor, found '
                         f'{text.count(old)}: {old[:70]!r}')
    return text.replace(old, new)


def patch_makefile(source):
    path = source / 'Makefile'
    text = path.read_text()
    text = text.replace('RISCV_MARCH     ?= rv32ima_zicsr_zifencei',
                        'RISCV_MARCH     ?= rv32imac_zicsr_zifencei')

    # Upgrade the early RV32 patch which did not set medany for C objects.
    legacy = ("  else\n    OS_CFLAGS :=\n    ifeq ($(RV32),1)\n"
              "      OS_LFLAGS := -static '-Wl,-elf2flt=-r -s$(RV32_FLAT_STACK)'\n"
              "    else\n      OS_LFLAGS := -no-pie\n    endif\n  endif\n")
    current = ("  else\n    ifeq ($(RV32),1)\n      OS_CFLAGS := -mcmodel=medany\n"
               "      OS_LFLAGS := -static '-Wl,-elf2flt=-r -s$(RV32_FLAT_STACK)'\n"
               "    else\n      OS_CFLAGS :=\n      OS_LFLAGS := -no-pie\n    endif\n  endif\n")
    if legacy in text:
        text = text.replace(legacy, current)

    # --- 1. Configurable RV32 toolchain and knobs -------------------------
    text = replace(
        text,
        'TARGET_PLATFORM ?= PLATFORM_SDL2\n'
        'TARGET_OS       ?= NONE\n'
        'TILE_RENDERER   ?= RENDERER_EASY_DRAW\n',
        'TARGET_PLATFORM ?= PLATFORM_SDL2\n'
        'TARGET_OS       ?= NONE\n'
        'TILE_RENDERER   ?= RENDERER_EASY_DRAW\n'
        '\n'
        '# RV32 (Z-Core / no-MMU Linux) cross build configuration.\n'
        '# Override on the command line, e.g. RISCV_SYSROOT=/path/to/sysroot.\n'
        'RISCV_PREFIX    ?= riscv32-buildroot-linux-uclibc-\n'
        'RISCV_CC        ?= $(RISCV_PREFIX)gcc\n'
        'RISCV_CXX       ?= $(RISCV_PREFIX)g++\n'
        'RISCV_AS        ?= $(RISCV_PREFIX)as\n'
        'RISCV_AR        ?= $(RISCV_PREFIX)ar\n'
        'RISCV_OBJCOPY   ?= $(RISCV_PREFIX)objcopy\n'
        'RISCV_STRIP     ?= $(RISCV_PREFIX)strip\n'
        'RISCV_SYSROOT   ?= $(shell $(RISCV_CC) -print-sysroot)\n'
        'RISCV_MARCH     ?= rv32imac_zicsr_zifencei\n'
        'RISCV_MABI      ?= ilp32\n'
        'RV32_FLAT_STACK ?= 1048576\n'
        'ENABLE_AUDIO    ?= 1\n',
        'Makefile')

    # Reconstruct our goal block to upgrade older patch revisions without
    # inserting another copy when the renderer setting changes.
    for renderer in ('', '  TILE_RENDERER := RENDERER_FAST_DRAW\n'):
        block = ('ifeq (linux-rv32,$(MAKECMDGOALS))\n  PORTABLE := 1\n'
                 '  TARGET_OS := LINUX\n  RV32 := 1\n' + renderer + 'endif\n')
        text = text.replace(block, '')

    # --- 2. `linux-rv32` goal detection -----------------------------------
    text = replace(
        text,
        'ifeq (linux,$(MAKECMDGOALS))\n'
        '  PORTABLE := 1\n'
        '  TARGET_OS := LINUX\n'
        'endif\n',
        'ifeq (linux,$(MAKECMDGOALS))\n'
        '  PORTABLE := 1\n'
        '  TARGET_OS := LINUX\n'
        'endif\n'
        'ifeq (linux-rv32,$(MAKECMDGOALS))\n'
        '  PORTABLE := 1\n'
        '  TARGET_OS := LINUX\n'
        '  RV32 := 1\n'
        'endif\n',
        'Makefile')

    text = replace(text, '  RV32 := 1\n',
                   '  RV32 := 1\n  TILE_RENDERER := RENDERER_FAST_DRAW\n', 'Makefile')

    # --- 3. Toolchain prefix ----------------------------------------------
    text = replace(
        text,
        '  else # LINUX\n'
        '    PREFIX :=\n'
        '  endif # TARGET_OS\n',
        '  else # LINUX\n'
        '    ifeq ($(RV32),1)\n'
        '      PREFIX := $(RISCV_PREFIX)\n'
        '    else\n'
        '      PREFIX :=\n'
        '    endif\n'
        '  endif # TARGET_OS\n',
        'Makefile')

    # --- 4. SDL prefix for the target sysroot -----------------------------
    text = replace(
        text,
        '  PLATFORM_LFLAGS :=\n'
        '  PLATFORM_INCLUDES :=\n',
        '  ifeq ($(RV32),1)\n'
        '    SDL_DIR := $(RISCV_SYSROOT)/usr\n'
        '  endif\n'
        '\n'
        '  PLATFORM_LFLAGS :=\n'
        '  PLATFORM_INCLUDES :=\n',
        'Makefile')

    # --- 5. Link flags: static bFLT for no-MMU Linux ----------------------
    text = replace(
        text,
        '  else\n'
        '    OS_CFLAGS :=\n'
        '    OS_LFLAGS := -no-pie\n'
        '  endif\n',
        '  else\n'
        '    ifeq ($(RV32),1)\n'
        '      OS_CFLAGS := -mcmodel=medany\n'
        '      OS_LFLAGS := -static \'-Wl,-elf2flt=-r -s$(RV32_FLAT_STACK)\'\n'
        '    else\n'
        '      OS_CFLAGS :=\n'
        '      OS_LFLAGS := -no-pie\n'
        '    endif\n'
        '  endif\n',
        'Makefile')

    # --- 6. Separate object directory -------------------------------------
    text = replace(
        text,
        'PORTABLE_ROM_NAME := $(FILE_NAME)$(BIT_WIDTH)$(BUILD_FEXTENSION)\n'
        'PORTABLE_OBJ_DIR_NAME := $(BUILD_DIR)/pc$(BIT_WIDTH)\n',
        'PORTABLE_ROM_NAME := $(FILE_NAME)$(BIT_WIDTH)$(BUILD_FEXTENSION)\n'
        'PORTABLE_OBJ_DIR_NAME := $(BUILD_DIR)/pc$(BIT_WIDTH)\n'
        'ifeq ($(RV32),1)\n'
        '  PORTABLE_ROM_NAME := $(FILE_NAME)-rv32\n'
        '  PORTABLE_OBJ_DIR_NAME := $(BUILD_DIR)/rv32\n'
        'endif\n',
        'Makefile')

    # --- 7. Assembler flags -----------------------------------------------
    text = replace(
        text,
        '  ASFLAGS := --$(BIT_WIDTH) $(ASFLAGS64) --defsym VER_64BIT=$(IS64BIT) '
        '--defsym MODERN=$(MODERN) --defsym PORTABLE=1 --defsym UBFIX=1\n',
        '  ifeq ($(RV32),1)\n'
        '    ASFLAGS := -march=$(RISCV_MARCH) -mabi=$(RISCV_MABI) $(ASFLAGS64) '
        '--defsym VER_64BIT=$(IS64BIT) --defsym MODERN=$(MODERN) '
        '--defsym PORTABLE=1 --defsym UBFIX=1\n'
        '  else\n'
        '    ASFLAGS := --$(BIT_WIDTH) $(ASFLAGS64) --defsym VER_64BIT=$(IS64BIT) '
        '--defsym MODERN=$(MODERN) --defsym PORTABLE=1 --defsym UBFIX=1\n'
        '  endif\n',
        'Makefile')

    # --- 8. Compiler/preprocessor architecture flags ----------------------
    text = replace(
        text,
        '  CPPFLAGS += -std=gnu99 -D NONMATCHING -D PORTABLE -D $(TARGET_PLATFORM) '
        '-D $(TILE_RENDERER) -D UBFIX $(CPPFLAGS64) $(PLATFORM_INCLUDES) '
        '-I$(SDL_DIR)/include -L$(SDL_DIR)/lib\n'
        '  MODERNCC := $(PREFIX)gcc\n'
        '  PATH_MODERNCC := PATH="$(PATH)" $(MODERNCC)\n'
        '  CPP := $(PREFIX)cpp -m$(BIT_WIDTH)\n',
        '  ifeq ($(RV32),1)\n'
        '    ARCH_FLAGS := -march=$(RISCV_MARCH) -mabi=$(RISCV_MABI)\n'
        '    CPP_ARCH_FLAGS := -march=$(RISCV_MARCH) -mabi=$(RISCV_MABI)\n'
        '    TARGET_DEFS := -DPOKE_ZCORE=1 -DENABLE_AUDIO=$(ENABLE_AUDIO)\n'
        '  else\n'
        '    ARCH_FLAGS := -m$(BIT_WIDTH)\n'
        '    CPP_ARCH_FLAGS := -m$(BIT_WIDTH)\n'
        '    TARGET_DEFS := -DENABLE_AUDIO=$(ENABLE_AUDIO)\n'
        '  endif\n'
        '  CPPFLAGS += -std=gnu99 -D NONMATCHING -D PORTABLE -D $(TARGET_PLATFORM) '
        '-D $(TILE_RENDERER) -D UBFIX $(TARGET_DEFS) $(CPPFLAGS64) '
        '$(PLATFORM_INCLUDES) -I$(SDL_DIR)/include -L$(SDL_DIR)/lib\n'
        '  MODERNCC := $(PREFIX)gcc\n'
        '  PATH_MODERNCC := PATH="$(PATH)" $(MODERNCC)\n'
        '  CPP := $(PREFIX)cpp $(CPP_ARCH_FLAGS)\n',
        'Makefile')

    # --- 9. CFLAGS architecture flag --------------------------------------
    text = replace(
        text,
        '-Wimplicit -Wparentheses -Wunused -m$(BIT_WIDTH) -std=gnu99',
        '-Wimplicit -Wparentheses -Wunused $(ARCH_FLAGS) -std=gnu99',
        'Makefile')

    # --- 10. SDL2 link libraries ------------------------------------------
    text = replace(
        text,
        '  ifeq ($(TARGET_PLATFORM), PLATFORM_SDL2)\n'
        '    PLATFORM_LFLAGS += -lSDL2main -lSDL2 -lm\n',
        '  ifeq ($(TARGET_PLATFORM), PLATFORM_SDL2)\n'
        '    ifeq ($(RV32),1)\n'
        '      PLATFORM_LFLAGS += -lSDL2 -lm -lpthread\n'
        '    else\n'
        '      PLATFORM_LFLAGS += -lSDL2main -lSDL2 -lm\n'
        '    endif\n',
        'Makefile')

    # --- 11. Goal wiring ---------------------------------------------------
    text = replace(
        text,
        '.PHONY: all rom modern compare winwsl linux\n',
        '.PHONY: all rom modern compare winwsl linux linux-rv32\n',
        'Makefile')
    text = replace(
        text,
        'winwsl: all\n'
        'linux: all\n',
        'winwsl: all\n'
        'linux: all\n'
        'linux-rv32: all\n',
        'Makefile')

    # --- 12. Audio trimming when ENABLE_AUDIO=0 ---------------------------
    text = replace(
        text,
        'MID_OBJS := $(patsubst $(MID_SUBDIR)/%.mid,$(MID_BUILDDIR)/%.o,$(MID_SRCS))\n',
        'MID_OBJS := $(patsubst $(MID_SUBDIR)/%.mid,$(MID_BUILDDIR)/%.o,$(MID_SRCS))\n'
        'ifeq ($(ENABLE_AUDIO),0)\n'
        '  MID_SRCS := $(MID_SUBDIR)/mus_dummy.mid\n'
        '  MID_OBJS := $(MID_BUILDDIR)/mus_dummy.o\n'
        'endif\n',
        'Makefile')

    path.write_text(text)


# ---------------------------------------------------------------------------
# src/platform/sdl2.c integration
# ---------------------------------------------------------------------------
def patch_sdl2(source):
    """Use a bounded game tick and an opaque, direct window framebuffer.

    Replace whole functions so pristine and previously patched checkouts both
    upgrade identically. Preserve upstream platform/flash/input implementations.
    """
    path = source / 'src/platform/sdl2.c'
    text = path.read_text()
    if '#include "poke-runtime.h"' not in text:
        text = replace(text, '#include "platform/system.h"\n',
                       '#include "platform/system.h"\n#include "poke-runtime.h"\n', 'sdl2.c')
    if '#include "poke-profile.h"' not in text:
        text = replace(text, '#include "poke-runtime.h"\n',
                       '#include "poke-runtime.h"\n#include "poke-profile.h"\n', 'sdl2.c')
    text = text.replace('/* One completed emulated frame per iteration. Never accumulate catch-up work\n'
                        ' * on the 50 MHz target; count frames only after drawing and VBlank finish. */\n', '')
    start = text.index('int main(int argc, char **argv)\n{')
    end = text.index('static void ReadSaveFile(char *path)\n{', start)
    text = text[:start] + (ROOT / 'userspace/ports/poke-main.inc').read_text() + '\n' + text[end:]
    start = text.index('void VDraw(SDL_Texture *texture)\n{')
    end = text.index('int DoMain(void *', start)
    text = text[:start] + (ROOT / 'userspace/ports/poke-vdraw.inc').read_text() + '\n' + text[end:]
    if '    if (!ZCore_PokeAudio())\n        return;\n' not in text:
        text = replace(text, 'void Platform_QueueAudio(float *audioBuffer, s32 samplesPerFrame)\n{\n',
                       'void Platform_QueueAudio(float *audioBuffer, s32 samplesPerFrame)\n{\n'
                       '    if (!ZCore_PokeAudio())\n        return;\n', 'sdl2.c')
    if '    u16 scripted = ZCore_PokeKeys();' not in text:
        text = replace(text, 'u16 Platform_GetKeyInput(void)\n{\n',
                       'u16 Platform_GetKeyInput(void)\n{\n'
                       '    u16 scripted = ZCore_PokeKeys();\n'
                       '    if (scripted)\n        return keys | scripted;\n', 'sdl2.c')
    for event, op in [('UP', '&= ~'), ('DOWN', '|= ')]:
        for button, alias in [('A_BUTTON', 'c'), ('SELECT_BUTTON', 'TAB')]:
            anchor = f'            HANDLE_KEY{event}({button})\n'
            addition = f'            case SDLK_{alias}:\n                keys {op}{button}; break;\n'
            if addition not in text:
                text = replace(text, anchor, anchor + addition, 'sdl2.c')
    # A missing/unwritable save file must not be dereferenced.
    anchor = '    fseek(sSaveFile, 0, SEEK_END);\n'
    guard = ('    if (!sSaveFile)\n    {\n'
             '        memset(FLASH_BASE, 0xFF, sizeof(FLASH_BASE));\n'
             '        return;\n    }\n')
    if guard not in text:
        text = replace(text, anchor, guard + anchor, 'sdl2.c')
    path.write_text(text)


def patch_renderers(source):
    # Plain char is unsigned on RISC-V: a descending char loop never reaches
    # -1. Use an int for the sentinel in both upstream renderer variants.
    for name in ('gba_fast_draw.c', 'gba_easy_draw.c'):
        path = source / 'src/platform' / name
        text = path.read_text()
        old = 'for (char prsub = scanline.prioritySortedBgsCount[prnum] - 1; prsub >= 0; prsub--)'
        new = 'for (int prsub = scanline.prioritySortedBgsCount[prnum] - 1; prsub >= 0; prsub--)'
        expected = 2 if name == 'gba_fast_draw.c' else 1
        if old in text:
            if text.count(old) != expected:
                raise SystemExit(f'{path}: unexpected priority loop count')
            text = text.replace(old, new)
        elif text.count(new) != expected:
            raise SystemExit(f'{path}: missing priority loops')
        path.write_text(text)



def patch_draw_profile(source):
    """Compile-time optional exclusive renderer buckets, no per-pixel probes."""
    path=source / 'src/platform/gba_fast_draw.c'
    text=path.read_text()
    if '#include "poke-draw-profile.h"' in text:
        text=text.replace('#include "poke-draw-profile.h"\n','')
        import re
        text=re.sub(r'ZCD_CALL\(ZCD_(?:AFF_SPRITE|SPRITE), (Draw(?:NonAffine|Affine)Sprite\([^;\n]*\))\);',r'\1;',text)
        path.write_text(text.replace('#include "global.h"', '#include "poke-draw-profile.h"\n#include "global.h"',1))
        return
    text=text.replace('#include "global.h"', '#include "poke-draw-profile.h"\n#include "global.h"',1)
    import re
    calls={
        'RenderBGScanlineNoEffect':'ZCD_BG', 'RenderBGScanlineWin':'ZCD_BG_WIN',
        'RenderBGScanlineBlend':'ZCD_BG_BLEND','RenderBGScanlineWinBlend':'ZCD_BG_WIN_BLEND',
        'RenderRotScaleBGScanlineNoEffect':'ZCD_AFF_BG','RenderRotScaleBGScanlineWin':'ZCD_AFF_BG_WIN',
        'RenderRotScaleBGScanlineBlend':'ZCD_AFF_BG_BLEND','RenderRotScaleBGScanlineWinBlend':'ZCD_AFF_BG_WIN_BLEND',
        'DrawSpritesWinMask':'ZCD_OBJ_MASK','DrawSprites':'ZCD_SPRITE_DISPATCH',
        'DrawScanline':'ZCD_SCANLINE',
    }
    for name,bucket in calls.items():
        pattern=r'(?m)^(\s*)('+name+r'\([^;\n]*\));'
        text,count=re.subn(pattern,lambda m:m[1]+'ZCD_CALL('+bucket+', '+m[2]+');',text)
        if not count:raise SystemExit(f'{path}: missing draw profile call {name}')
    start=text.index('static void DrawScanline(')
    end=text.index('uint16_t *memsetu16(',start)
    part=text[start:end]
    part=part.replace('{\n', '{\n    ZCD_BEGIN(ZCD_SETUP);\n',1)
    part=part.replace('    switch (mode)', '    ZCD_END(ZCD_SETUP);\n    switch (mode)',1)
    text=text[:start]+part+text[end:]
    start=text.index('void DrawFrame(')
    part=text[start:]
    part=part.replace('{\n', '{\n    ZCD_FRAME_BEGIN();\n',1)
    part=part.replace('        REG_VCOUNT = i;', '        ZCD_BEGIN(ZCD_VCOUNT);\n        REG_VCOUNT = i;')
    part=part.replace('        // backdrop color brightness effects', '        ZCD_END(ZCD_VCOUNT);\n        ZCD_BEGIN(ZCD_BACKDROP);\n        // backdrop color brightness effects')
    part=part.replace('        ZCD_CALL(ZCD_SCANLINE,', '        ZCD_END(ZCD_BACKDROP);\n        ZCD_CALL(ZCD_SCANLINE,')
    part=part.replace('        REG_DISPSTAT |= INTR_FLAG_HBLANK;', '        ZCD_BEGIN(ZCD_HBLANK_STATE);\n        REG_DISPSTAT |= INTR_FLAG_HBLANK;')
    part=part.replace('        RunDMAs(DMA_HBLANK);', '        ZCD_CALL(ZCD_HBLANK_DMA, RunDMAs(DMA_HBLANK));')
    part=part.replace('            gIntrTable[3]();', '            ZCD_CALL(ZCD_HBLANK_CB, gIntrTable[3]());')
    part=part.replace('        REG_DISPSTAT &= ~INTR_FLAG_VCOUNT;', '        REG_DISPSTAT &= ~INTR_FLAG_VCOUNT;\n        ZCD_END(ZCD_HBLANK_STATE);')
    part=part.replace('\n}\n#endif', '\n    ZCD_FRAME_END();\n}\n#endif')
    text=text[:start]+part
    path.write_text(text)


def patch_intro(source):
    """Allow skipping the copyright screen on button press, and cap the
    wait to 30 frames instead of 140 frames (which is >1 minute at ~2-3 FPS)."""
    path = source / 'src/intro.c'
    text = path.read_text()
    text = replace(
        text,
        '    default:\n'
        '        UpdatePaletteFade();\n'
        '        gMain.state++;\n'
        '        GameCubeMultiBoot_Main(&gMultibootProgramStruct);\n'
        '        break;\n',
        '    default:\n'
        '        UpdatePaletteFade();\n'
        '        gMain.state++;\n'
        '#ifdef POKE_ZCORE\n'
        '        if (gMain.newKeys != 0 || gMain.state >= 30)\n'
        '            gMain.state = COPYRIGHT_START_FADE;\n'
        '#endif\n'
        '        GameCubeMultiBoot_Main(&gMultibootProgramStruct);\n'
        '        break;\n',
        'intro.c')
    path.write_text(text)


def patch_specials(source):
    """RISC-V has no 16-bit relocation, so SPECIAL_* must be assembly-time
    absolute symbols rather than linker-resolved globals.  Emitting them as
    local .set values in every translation unit is byte-identical on ARM/GBA
    and lets `.short SPECIAL_x` resolve without a relocation."""
    path = source / 'data/specials.inc'
    text = path.read_text()
    text = replace(
        text,
        '\t.macro def_special ptr:req, waitstate=0\n'
        '\t.if ALLOCATE_SPECIAL_TABLE\n'
        '\t.global SPECIAL_\\ptr\n'
        '\t.set SPECIAL_\\ptr, __special__\n'
        '\tptrvalue \\ptr\n'
        '\t.endif\n',
        '\t.macro def_special ptr:req, waitstate=0\n'
        '\t.set SPECIAL_\\ptr, __special__\n'
        '\t.if ALLOCATE_SPECIAL_TABLE\n'
        '\t.global SPECIAL_\\ptr\n'
        '\tptrvalue \\ptr\n'
        '\t.endif\n',
        'data/specials.inc')
    path.write_text(text)


def patch_audio(source):
    """When audio is disabled for Z-Core (which has no audio hardware),
    stub out the raw PCM audio samples in direct_sound_data.inc and redirect
    all song table entries to mus_dummy so 15MB of dead audio data is omitted."""
    ds_path = source / 'sound/direct_sound_data.inc'
    if ds_path.exists():
        labels = [line.strip() for line in ds_path.read_text().splitlines() if '::' in line]
        if labels and len(labels) > 500:
            content = '\t.align 2\n' + '\n'.join(labels) + '\ndummy_sample_data:\n\t.short 0, 0\n\t.int 44100, 0, 0, 0\n'
            ds_path.write_text(content)

    st_path = source / 'sound/song_table.inc'
    if st_path.exists():
        lines = st_path.read_text().splitlines()
        new_lines = []
        for line in lines:
            if line.strip().startswith('song '):
                parts = line.split(',')
                new_lines.append(f'\tsong mus_dummy,{parts[1]},{parts[2]}')
            else:
                new_lines.append(line)
        st_path.write_text('\n'.join(new_lines) + '\n')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    args = parser.parse_args()
    source = args.source.resolve()
    if not (source / 'Makefile').exists():
        raise SystemExit(f'{source}: not a pokeemerald-sdl2pc checkout')
    patch_makefile(source)
    makefile=source/'Makefile'
    make_text=makefile.read_text().replace('$(C_BUILDDIR)/platform/gba_fast_draw.o: override CFLAGS += $(if $(filter 1,$(DRAW_PROFILE)),-DZCORE_POKE_DRAW_PROFILE)\n','')
    profile_rule='$(C_BUILDDIR)/platform/gba_fast_draw.o: override CPPFLAGS += $(if $(filter 1,$(DRAW_PROFILE)),-DZCORE_POKE_DRAW_PROFILE)'
    if profile_rule not in make_text:
        makefile.write_text(make_text+'\n'+profile_rule+'\n')
    patch_sdl2(source)
    patch_renderers(source)
    patch_draw_profile(source)
    patch_intro(source)
    patch_specials(source)
    patch_audio(source)
    for name in ('poke-runtime.c', 'poke-runtime.h', 'poke-profile.h', 'poke-draw-profile.h'):
        shutil.copy2(ROOT / 'userspace/ports' / name, source / 'src/platform' / name)
    shutil.copy2(ROOT / 'userspace/include/zcore_lcd.h', source / 'src/platform/zcore_lcd.h')
    print('Prepared pokeemerald for RV32/Z-Core:', source)
    print('  Makefile:      linux-rv32 target, configurable RISCV_* toolchain')
    print('  src/platform:  sdl2.c runtime hooks, poke-runtime.{c,h}, optional poke-profile.h')
    print('  data:          SPECIAL_* as assembly-time absolute symbols (RV32)')
    print('  sound:         stubbed audio data and songs (ENABLE_AUDIO=0)')


if __name__ == '__main__':
    main()
