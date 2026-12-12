#!/bin/sh
# SPDX-License-Identifier: MIT
#
# Cross-compile the pokeemerald PC port natively for
#   Linux + RISC-V RV32IMAC_Zicsr_Zifencei + ILP32
# using the `linux-rv32` target added to the port's Makefile.
#
# The host tools (bin2c, gbagfx, preproc, mid2agb, ...) are built for the host;
# the game is built with the RISC-V cross compiler and linked against the
# target sysroot's static SDL2.  By default the result is emitted next to the
# source as `pokeemerald-rv32`, a relocatable bFLT image for no-MMU Linux.
#
# Usage:
#   scripts/build-rv32-linux.sh --source SOURCE [options]
#
# Options:
#   --source DIR            pokeemerald-sdl2pc checkout (required)
#   --cross PREFIX          cross tool prefix; default riscv32-buildroot-linux-uclibc-
#                           (absolute paths work and avoid PATH ambiguity)
#   --sysroot DIR           target sysroot; default: `--cross gcc -print-sysroot`
#   --jobs N                parallel make jobs; default: nproc
#   --draw-profile 0|1     optional renderer probes (default 0; runtime POKE_DRAW_PROFILE=1)
#   --audio 0|1             build SDL audio support; default 0 (target has none)
#   --stack BYTES           bFLT stack size; default 1048576
#   --host-tools-prefix DIR prefix whose bin/ has the host compiler and
#                           pkg-config (default /usr).  Needed when the cross
#                           pkg-config would otherwise shadow the host one.
#   --prepare               run scripts/prepare-poke.py first
#
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
SOURCE=
CROSS=${TARGET_CROSS:-riscv32-buildroot-linux-uclibc-}
SYSROOT=
JOBS=
AUDIO=0
STACK=1048576
HOST_PREFIX=/usr
DO_PREPARE=0
DRAW_PROFILE=0

while [ $# -gt 0 ]; do
    case "$1" in
        --source) SOURCE=$2; shift 2 ;;
        --cross) CROSS=$2; shift 2 ;;
        --sysroot) SYSROOT=$2; shift 2 ;;
        --jobs) JOBS=$2; shift 2 ;;
        --audio) AUDIO=$2; shift 2 ;;
        --draw-profile) DRAW_PROFILE=$2; shift 2 ;;
        --stack) STACK=$2; shift 2 ;;
        --host-tools-prefix) HOST_PREFIX=$2; shift 2 ;;
        --prepare) DO_PREPARE=1; shift ;;
        -h|--help) sed -n '2,30p' "$0"; exit 0 ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
done

[ -n "$SOURCE" ] || { echo "--source is required" >&2; exit 2; }
SOURCE=$(CDPATH= cd -- "$SOURCE" && pwd)
[ -f "$SOURCE/Makefile" ] || { echo "$SOURCE: not a pokeemerald checkout" >&2; exit 2; }
[ -n "$JOBS" ] || JOBS=$(nproc 2>/dev/null || echo 4)

# The cross prefix may be absolute (preferred) or resolved through PATH.

if [ -z "$SYSROOT" ]; then
    SYSROOT=$("${CROSS}gcc" -print-sysroot 2>/dev/null || true)
fi
[ -n "$SYSROOT" ] || { echo "cannot determine sysroot; pass --sysroot" >&2; exit 2; }

if [ "$DO_PREPARE" = 1 ]; then
    python3 "$ROOT/scripts/prepare-poke.py" "$SOURCE"
fi

# The port builds its own host tools (bin2c, gbagfx, preproc, mid2agb, ...)
# with a host compiler and host libpng.  Buildroot exports the target
# toolchain, flags and sysroot through the environment, which would make the
# tools compile with -march=rv32... and pull headers from the target sysroot,
# so strip that configuration here.  The game itself ignores the environment:
# it uses the explicit RISCV_* and SDL_DIR make variables below.
unset CC CXX AR AS LD NM RANLIB STRIP OBJCOPY OBJDUMP CPP FC \
      CFLAGS CXXFLAGS LDFLAGS CPPFLAGS \
      PKG_CONFIG PKG_CONFIG_PATH PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR \
      STAGING_DIR TARGET_DIR TARGET_CROSS 2>/dev/null || true

# Put the host toolchain ahead of any cross toolchain so the host tools link
# against host libraries; the game itself uses the absolute CROSS prefix.
PATH="$HOST_PREFIX/bin:$PATH"
export PATH

# Make does not track changes to -march in its object dependencies.
# Discard only generated RV32 objects when upgrading an older local checkout.
python3 - "$SOURCE" <<'PYCODE'
from pathlib import Path
import shutil
import sys
source = Path(sys.argv[1])
stamp = source / '.zcore-rv32-isa'
isa = 'rv32imac_zicsr_zifencei'
if not stamp.is_file() or stamp.read_text().strip() != isa:
    shutil.rmtree(source / 'build/rv32', ignore_errors=True)
    for suffix in ('', '.gdb', '.elf'):
        (source / ('pokeemerald-rv32' + suffix)).unlink(missing_ok=True)
    stamp.write_text(isa + '\n')
PYCODE

case "$DRAW_PROFILE" in 0|1) ;; *) echo "--draw-profile must be 0 or 1" >&2; exit 2 ;; esac
if [ ! -f "$SOURCE/.zcore-draw-profile" ] || [ "$(cat "$SOURCE/.zcore-draw-profile")" != "$DRAW_PROFILE" ]; then
    rm -f "$SOURCE/build/rv32/src/platform/gba_fast_draw.o"
    echo "$DRAW_PROFILE" > "$SOURCE/.zcore-draw-profile"
fi

echo "Building pokeemerald for RV32IMAC Linux"
echo "  source:  $SOURCE"
echo "  cross:   $CROSS"
echo "  sysroot: $SYSROOT"
echo "  audio:   $AUDIO   jobs: $JOBS"

exec make -C "$SOURCE" linux-rv32 -j"$JOBS" \
    RISCV_PREFIX="$CROSS" \
    RISCV_MARCH=rv32imac_zicsr_zifencei \
    RISCV_SYSROOT="$SYSROOT" \
    ENABLE_AUDIO="$AUDIO" \
    DRAW_PROFILE="$DRAW_PROFILE" \
    RV32_FLAT_STACK="$STACK"
