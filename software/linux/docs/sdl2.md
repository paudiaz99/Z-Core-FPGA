# SDL2 on Z-Core

The external `zcore-sdl2` package builds actual SDL2 2.30.12 as a static library
for RV32IMAC/ILP32 no-MMU Linux. The `zcore` video backend uses the existing
`/dev/zcore-vga` driver; no FPGA changes or GPU are required. The first application
is `sdl-demo`, a textured sprite with color bars and keyboard controls.
The full candidate adds [five original game ports, Snake/Tetris and a games menu](games.md).

To load the staged candidate when hardware operation is intended:

```sh
python3 scripts/reboot.py --images build/sdl2-images --reprogram
python3 scripts/console.py --interactive
```

This reloads the existing matching FPGA bitstream and uploads the candidate
kernel. Building, staging and host/simulation tests perform no hardware access.

On a Linux image containing the demo, use the interactive serial console:

```sh
sdl-demo
sdl-demo --frames 3
```

WASD and arrows move the sprite. Space changes its color. Q, Escape and Ctrl-C
quit. Output appears on VGA, with startup and frame statistics on the terminal.
SIGINT/SIGTERM also request a clean exit. The backend restores terminal settings
and file flags on exit and on initialization errors.

The backend provides one fixed 320x200 display/window. SDL surfaces and the
software renderer draw to a 32-bit RGB buffer; each update converts it to a
complete 64,000-byte RGB332 frame. SDL textures, software blits and normal file,
timer and pthread APIs are retained. Rendering is capped at 20 frames/second in
the demo; this is a requested limit, not a measured board frame rate. The
display's reported 60 Hz is scanout refresh, not rendering performance.

Terminal characters become keydown events. Each key releases independently
after 140 ms unless refreshed; basic ANSI/SS3 arrow sequences are recognized,
including sequences split across reads. A standalone Escape has a 40 ms
recognition delay. Multiple recent characters can overlap, but a terminal does
not provide physical press/release events or reliable modifiers. A future
explicit UART input protocol or keyboard/controller driver is needed for
reliable sustained combinations. This version has no audio, joystick, GPU,
window resizing, higher-resolution scaling or SDL1 compatibility.

`SDL_ZCORE_VGA` overrides the device path for host tests. It must identify an
existing writable file/device; the backend does not create it. A regular file
captures consecutive raw RGB332 frames. The normal device must accept exactly
one complete frame per write; partial writes are treated as errors.

## Build and verification

```sh
make fetch
# On a fresh checkout:
make configure
make userspace
make test-sdl2
make sdl-images
```

For an existing configured Buildroot tree, enable `BR2_PACKAGE_ZCORE_SDL2=y`
and run `olddefconfig` rather than resetting unrelated options with `configure`.
The applications package selects it automatically. Backend edits are copied
on `zcore-sdl2-rebuild`; configure integration changes require reconfiguration.
Then relink applications and rebuild the embedded filesystem/kernel:

```sh
make -C sources/buildroot-2025.02.1 O="$PWD/build/buildroot" zcore-sdl2-rebuild
make -C sources/buildroot-2025.02.1 O="$PWD/build/buildroot" zcore-apps-rebuild
make userspace
python3 scripts/verify-build.py build/buildroot
```

The package preserves static-only linking, builds PIC code, disables SDL's
dynamic API replacement for this backend, guards the unused dynamic-loader
header, and avoids getauxval detection because the toolchain lacks sys/auxv.h.
Unsupported subsystems are disabled through configure. It installs SDL headers
and libSDL2.a into the cross-toolchain sysroot and upstream license into the
root filesystem. Each game must be relinked when this static library changes.

`make test-sdl2` builds the same feature selection natively and exercises the
actual backend through SDL: all RGB332 values, surfaces, software rendering and
textures, key state/release/repeats, split arrow sequences, quit, repeated
initialization, missing device and failed writes. Pseudo-terminal demo tests
check movement, bounded frame output, termination and terminal restoration.
These tests access no board or UART. `make test` covers existing host regressions.

After building the current RTL model with `hardware/run-linux-sim.py --build-only`,
run `python3 scripts/sim-sdl2.py`. It checks the candidate hashes, boots Linux,
runs the bFLT demo twice for three/two frames, requires both exit statuses to be
zero and a final shell prompt, then stops the idle model. Success is recorded
in the candidate manifest. The monitor defaults to a 30-minute wall timeout;
executing and decompressing the entire initramfs on the RTL model is slow.

The initial candidate is staged in `build/sdl2-images/`, leaving the canonical
release in `build/images/` intact. Refer to the candidate manifest and simulation
log for validation status. `make sdl-images` refreshes the candidate and resets
its validation flags; rerun candidate checks after restaging. Physical VGA appearance and board performance require
hardware verification; simulation does not model SDRAM, CDC or FPGA timing.
