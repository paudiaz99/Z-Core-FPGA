#!/bin/sh
# SPDX-License-Identifier: MIT
# Host (x86) build of a recompiled game against the Z-Core runtime, for
# deterministic checksum tests.  Usage:
#   host-build.sh GEN_DIR OUT_DIR [RUNTIME_DIR]
# GEN_DIR holds gbrecomp output (rom.c, rom.h, rom_rom.c).  rom.o is cached
# in OUT_DIR and rebuilt only when rom.c changes.  With ROM_FILE=path the
# ROM is loaded from that file at run time instead of linked (as on target).
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
GEN=$1; OUT=$2; RT=${3:-$HERE/runtime}
CC=${HOSTCC:-gcc}
CFLAGS="${HOST_CFLAGS:--O2} -funsigned-char -fno-strict-aliasing -DGB_RECOMPILED_DISPATCH"
[ -f "$RT/include/gbrt_zcore.h" ] && CFLAGS="$CFLAGS -DGBRT_FB16"
INC="-I$RT/include -I$GEN -I$HERE/../../include"
mkdir -p "$OUT"
if [ ! -f "$OUT/rom.o" ] || [ "$GEN/rom.c" -nt "$OUT/rom.o" ]; then
    $CC $CFLAGS $INC -c "$GEN/rom.c" -o "$OUT/rom.o"
fi
[ -f "$OUT/rom_rom.o" ] && [ "$OUT/rom_rom.o" -nt "$GEN/rom_rom.c" ] || \
    $CC $CFLAGS -c "$GEN/rom_rom.c" -o "$OUT/rom_rom.o"
ROMOBJ="$OUT/rom_rom.o"
if [ -n "${ROM_FILE:-}" ]; then
    CFLAGS="$CFLAGS $("$HERE/rom-defs.sh" "$ROM_FILE" "$ROM_FILE")"
    ROMOBJ=
fi
OBJS=
for f in gbrt ppu audio interpreter hwtrace menu_gui_stubs asset_viewer_stubs; do
    $CC $CFLAGS -Wall $INC -c "$RT/src/$f.c" -o "$OUT/$f.o"
    OBJS="$OBJS $OUT/$f.o"
done
$CC $CFLAGS -Wall -Wextra $INC -c "$HERE/zcore-gb-main.c" -o "$OUT/main.o"
$CC $CFLAGS $OBJS "$OUT/main.o" "$OUT/rom.o" $ROMOBJ -lz -o "$OUT/game"
