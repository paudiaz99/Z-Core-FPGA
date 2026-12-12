# Native RV32 Pokémon Emerald port

Pokémon Emerald runs as native RV32IMAC/ILP32 code on Z-Core Linux, using the
pinned `NTx86/pokeemerald-sdl2pc` revision
`58b0783eb7b5335dc20e4d3b47226819da5cc32a`. No ARM interpreter is involved.

The dedicated image and bFLT executable are built and verified. The real game
passes host execution with the actual Z-Core SDL backend, including 600 changing
VGA frames through Professor Birch’s introduction. The corrected RV32 executable also completes 10 headless and 240 VGA frames
on the FPGA; the user confirms Pokémon on the monitor. The board/host
checksums match through frame 210. Remaining OLED work is tracked in
[POKEMON-OLED-HANDOFF.md](../POKEMON-OLED-HANDOFF.md). Evidence for this revision
is in [the validation directory](../logs/2026-10-17-pokemon-final/README.md).
The [initial static report](../logs/2026-10-17-poke-rv32/README.md) describes an
older, larger executable and is retained as history.

## Build and boot

```sh
make configure-poke
make poke-image JOBS=6
make poke-images
make boot-poke
```

The defaults stage into `$BUILD_OUT/poke-images`
and build in `$BUILD_OUT/buildroot-poke`.
`POKE_BUILDROOT`, `POKE_IMAGES`, and `BUILD_OUT` can be overridden in make.
The sparse image includes BusyBox, SDL2, Pokémon, perf/zcore-counters and the
OLED monitor/diagnostic; the other game ports and large utilities are disabled.

After editing the adapters in an existing Buildroot output, rebuild the packages
before regenerating the image:

```sh
make -C sources/buildroot-2025.02.1 \
  O=$BUILD_OUT/buildroot-poke \
  BR2_EXTERNAL="$PWD" zcore-poke-rebuild zcore-oledmon-rebuild
make poke-image JOBS=6
make poke-images
```

For a standalone checkout, `make poke-rv32` builds `games/pokeemerald-sdl2pc`
with `scripts/prepare-poke.py` and `scripts/build-rv32-linux.sh`. The latter sanitizes
Buildroot's cross-build environment before building the port's host asset tools.
The cross prefix, sysroot, jobs, audio setting and bFLT stack are configurable;
run the wrapper with `--help` for its options.

## Rendering and frame progression

The RV32 target selects `RENDERER_FAST_DRAW`. It produced byte-identical output
to `RENDERER_EASY_DRAW` for the 600-frame scripted intro/new-game test. This comparison
covers that sequence, not every battle or map.

Both renderer implementations use signed `int` for descending background
priority counters. RISC-V GCC defaults plain `char` to unsigned: the upstream
`char prsub >= 0` loop otherwise wraps forever on the first rendered scanline.
This was reproduced on the board and covered by a host build using
`-funsigned-char`.

The main loop runs one emulated game frame, draws it, executes VBlank, and then
increments the frame counter. Slow frames never accumulate unbounded catch-up
work. Headless runs count the same completed frames; `--frames 0` is rejected.

GBA pixels store red in bits 0–4, green in 5–9 and blue in 10–14. The adapter
converts those channels into the SDL window surface, ignoring bit 15's renderer
bookkeeping. The 240×160 image is centered at (40,20) in a fixed 320×200 window
with black borders. It calls `SDL_UpdateWindowSurface`; the existing backend
converts RGB888 to RGB332 and writes a complete frame to `/dev/zcore-vga`.
There is no streaming texture or alpha blend in this path.

The adapter reports initialization stages, the first completed frame, every 30th
frame, and a final frame checksum. Errors presenting a frame cause a nonzero
exit. SIGINT/SIGTERM and serial Ctrl-C stop the loop and restore the terminal.

## Target usage

```sh
pokeemerald --headless --frames 10
pokeemerald --frames 120 --press 0:start
pokeemerald
```

Use Z or C for A, X for B, arrows to move, Enter for Start, Backslash or Tab for
Select, and A/S for L/R. Serial keys are brief holds synthesized by the SDL
backend; they have no physical key-release events. The save file lives in
`/root/pokeemerald.sav`, which is RAM and disappears on reset.

Audio is disabled and its data trimmed in this board build. The current binary
is 12,638,608 bytes, with a 1 MiB stack and 14,241,328 bytes (13.58 MiB) for
`bss_end + stack`, before additional library allocations. The launcher sets `vm.nr_trim_pages=0`
when writable so the no-MMU loader retains its complete 16 MiB allocation.
Without that policy, RAM-file writes can occupy the trimmed tail and prevent
a later 16 MiB allocation despite ample total free RAM. This policy changes
the system-wide no-MMU mapping trim setting until reboot. Use the launcher
rather than invoking the binary directly. Keep the dedicated
image; the combined games image has not been revalidated with Pokémon added.
ISA is `rv32imac_zicsr_zifencei`, soft-float ILP32, with compressed instructions.
The output is bFLT revision 4 with RAM/GOTPIC flags `0x3`.

## Host validation

```sh
make test
make test-sdl2
python3 scripts/test-poke.py --binary /path/to/host/pokeemerald64
```

The last command requires a host game linked to the Z-Core SDL library built by
`make test-sdl2`, with `POKE_ZCORE=1`, `ENABLE_AUDIO=0`, and the fast renderer.
It tests actual RGB332 output, bounded headless execution, 120 changing game
frames, centered black borders, color channels with bit 15 clear/set, serial
Ctrl-C, SIGTERM, VGA write failure, and terminal restoration.

Run the same suite against a separate host build with `CFLAGS=-funsigned-char`;
ordinary x86 host builds use signed plain `char` and would miss the target's
original infinite renderer loop. The unsigned-char build passes all the tests
above; see `poke-unsigned-tests.log` in the validation directory.

The patcher is tested against the pristine pinned archive and is idempotent.
The RV32 package, root filesystem, kernel/image consistency and boot layout are
checked by `scripts/verify-build.py` and `scripts/boot.py`. CPU/cache RTL tests
pass; the Linux simulation harness does not model physical VGA/I2C signaling.

## Licensing

The upstream PC port has no separate license grant and embeds original game
data. `ZCORE_POKE_REDISTRIBUTE = NO` keeps this build for private board use.
The local runtime adapter is MIT. Provenance is installed under
`/usr/share/zcore/licenses/`.
