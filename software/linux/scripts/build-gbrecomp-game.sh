#!/bin/sh
# SPDX-License-Identifier: MIT
#
# Statically recompile a Game Boy (Color) ROM with gb-recompiled and build it
# for Z-Core Linux (RV32IMAC/ILP32, no MMU) as a relocatable bFLT against the
# Z-Core runtime in userspace/ports/gbrecomp.
#
# The ROM is not linked in: it is installed as a separate file and loaded into
# its own heap block, which keeps the executable's single contiguous no-MMU
# allocation one power-of-two size smaller.  The executable checks the file's
# size and header checksum against the ROM it was recompiled from.
#
# Usage:
#   scripts/build-gbrecomp-game.sh --rom ROM --name NAME --out DIR \
#       --recompiler GBRECOMP --installed-rom PATH [options]
#
# Options:
#   --trace FILE      entry points for --use-trace (bank:addr lines)
#   --source DIR      Z-Core runtime/front end (default userspace/ports/gbrecomp)
#   --cc COMPILER     cross compiler (default riscv32-buildroot-linux-uclibc-gcc)
#   --stack BYTES     bFLT stack size (default 65536)
#   --max-footprint B fail if text+data+bss+stack exceeds B bytes
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
ROM= NAME= OUT= RECOMP= INSTALLED= TRACE=
SRC=$ROOT/userspace/ports/gbrecomp
CC=${TARGET_CC:-riscv32-buildroot-linux-uclibc-gcc}
STACK=65536
MAX=0

while [ $# -gt 0 ]; do
    case "$1" in
        --rom) ROM=$2; shift 2 ;;
        --name) NAME=$2; shift 2 ;;
        --out) OUT=$2; shift 2 ;;
        --recompiler) RECOMP=$2; shift 2 ;;
        --installed-rom) INSTALLED=$2; shift 2 ;;
        --trace) TRACE=$2; shift 2 ;;
        --source) SRC=$2; shift 2 ;;
        --cc) CC=$2; shift 2 ;;
        --stack) STACK=$2; shift 2 ;;
        --max-footprint) MAX=$2; shift 2 ;;
        -h|--help) sed -n '2,24p' "$0"; exit 0 ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
done
for v in ROM NAME OUT RECOMP INSTALLED; do
    eval "[ -n \"\$$v\" ]" || { echo "missing --$(echo $v | tr A-Z a-z)" >&2; exit 2; }
done
[ -f "$ROM" ] || { echo "ROM not found: $ROM" >&2; exit 1; }

mkdir -p "$OUT/obj"
OUT=$(CDPATH= cd -- "$OUT" && pwd)
# gbrecomp names its output after the ROM file; use a space-free copy.
cp "$ROM" "$OUT/rom.gbc"
set -- "$OUT/rom.gbc" -o "$OUT/gen" --no-comments --no-scan --dispatch-blocks
[ -n "$TRACE" ] && set -- "$@" --use-trace "$TRACE"
"$RECOMP" "$@" > "$OUT/recompile.log" 2>&1 || { tail -20 "$OUT/recompile.log" >&2; exit 1; }

RT=$SRC/runtime
COMMON="-fPIC -ffunction-sections -fdata-sections -fno-asynchronous-unwind-tables
 -fno-unwind-tables -funsigned-char -fno-strict-aliasing -fno-common
 -march=rv32imac_zicsr_zifencei -mabi=ilp32 -DGB_RECOMPILED_DISPATCH -DGBRT_FB16
 -I$RT/include -I$OUT/gen -I$ROOT/userspace/include"
ROMDEFS=$(sh "$SRC/rom-defs.sh" "$OUT/rom.gbc" "$INSTALLED")

# The generated code is several MB; -Os keeps the image inside the next
# smaller power-of-two allocation.  The hand-written runtime stays at -O2.
pids=
"$CC" -Os $COMMON -c "$OUT/gen/rom.c" -o "$OUT/obj/rom.o" & pids="$pids $!"
for f in gbrt ppu audio interpreter hwtrace menu_gui_stubs asset_viewer_stubs; do
    "$CC" -O2 $COMMON -c "$RT/src/$f.c" -o "$OUT/obj/$f.o" & pids="$pids $!"
done
# ROMDEFS carries a quoted string literal; the installed path has no spaces.
case "$INSTALLED" in *[[:space:]]*) echo "--installed-rom must not contain spaces" >&2; exit 2 ;; esac
"$CC" -O2 $COMMON $ROMDEFS -c "$SRC/zcore-gb-main.c" -o "$OUT/obj/main.o" & pids="$pids $!"
fail=0
for p in $pids; do wait "$p" || fail=1; done
[ "$fail" = 0 ] || { echo "compilation failed" >&2; exit 1; }

# Do not add -Wl,--sort-section=name: the resulting bFLT jumps to a bogus
# address on the board (it trapped into the boot ROM every run, 2026-11-08).
"$CC" -O2 $COMMON -static -Wl,--gc-sections -Wl,-elf2flt="-r -s$STACK" \
    "$OUT"/obj/*.o -lz -o "$OUT/$NAME-bin"
# Installed copy of the ROM, gzip-compressed (the loader inflates it).
gzip -9nc "$OUT/rom.gbc" > "$OUT/rom.gbc.gz"

python3 - "$OUT/$NAME-bin" "$MAX" <<'EOF'
import struct, sys
path, limit = sys.argv[1], int(sys.argv[2])
h = open(path, 'rb').read(40)
if h[:4] != b'bFLT' or struct.unpack_from('>I', h, 4)[0] != 4:
    sys.exit(f'{path}: not a bFLT revision 4 image')
entry, ds, de, be, stack = struct.unpack_from('>5I', h, 8)
total = be + stack
pages = (total + 4095) // 4096
block = 4096 << max(0, (pages - 1).bit_length())
print(f'{path}: text {ds - 0x40} data {de - ds} bss {be - de} stack {stack}; '
      f'footprint {total} bytes -> {block / 1048576:g} MiB buddy block')
if limit and total > limit:
    sys.exit(f'{path}: footprint {total} exceeds {limit} bytes')
EOF
