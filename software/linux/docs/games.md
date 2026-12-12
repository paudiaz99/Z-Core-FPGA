# Games on Z-Core Linux

The full games candidate adds Wolfenstein 3D shareware, OpenTyrian, Mage Embler,
Prince of Persia (SDLPoP), and Cave Story (NXEngine-evo), alongside Snake/Tetris
and the existing DOOM port. Run `games` at the Linux shell for a numbered menu.
The first five use their original game engines, with adapters for the board's
320×200 VGA device and serial console. Audio is disabled.

## Commands and controls

| Game | Shell command | Controls |
| --- | --- | --- |
| Wolfenstein 3D | `wolf3d` | WASD move/turn, F fire, E open, Z strafe, R run, Esc menu |
| OpenTyrian | `opentyrian` | WASD move, arrows for menus, F fire, Space fire mode, Z/X sidekicks, Esc menu |
| Mage Embler | `mage-embler` | WASD/arrows cursor, Enter select, P skip dialog, Q/Esc exit |
| Prince of Persia | `prince` | WASD/arrows move, Space jump, F grab/walk/draw sword, Esc pause |
| Cave Story | `cavestory` | WASD/arrows move, Z jump/accept, X fire/back, C strafe, 1/2 weapons, I inventory, M map, Esc menu |
| Snake | `snake` | WASD/arrows move, P pause, R restart, Q/Esc exit |
| Tetris | `tetris` | A/D move, W rotate, S soft drop, Space hard drop, P pause, R restart, Q/Esc exit |
| Pokémon Yellow | `pokeyellow` | arrows/WASD, Z/C = A, X = B, Enter = Start, Tab = Select; on-screen touch buttons |
| Pokémon Silver | `pokesilver` | same as Pokémon Yellow |

Ctrl-C quits each port and returns to the shell. The [SDL backend](sdl2.md)
turns incoming serial characters into brief independent key holds. Repeated
characters extend a hold; there are no physical key release events or modifier
combinations. Terminal repeat settings affect control feel. Frame rates on the
physical board have not been measured.

Pokémon Emerald is also built natively for this board's RISC-V (`pokeemerald`,
no GBA emulation), but it is **not** part of this combined image: its 20.6 MiB
bFLT and 21.9 MiB run-time footprint do not fit alongside the games above. See
the [native RV32 Emerald port](RISCV_RV32_PORT.md) for the build, the RAM budget
and its current unverified status.

Pokémon Yellow and Pokémon Silver are statically recompiled from your own ROMs
into RV32 code (gb-recompiled, no emulator loop) and draw 160×144 on the touch
LCD with on-screen buttons. Each fits in a 4 MiB block, so both are part of this
image. See [Pokémon Yellow and Silver](pokemon-gb.md).

Cave Story and Mage retain their original 320×240 worlds and scale the complete
frame into 320×200. The other ports draw at 320×200. Cave Story uses bitmap fonts,
SDL_image and PNG support; it does not need SDL_ttf. Mage's RARS assembly is
translated to GNU assembler syntax and executes directly on the RV32 CPU.
Its original privileged monitor and audio routines are replaced by Linux/SDL
services; its original game logic, maps and sprites remain in the executable.

Wolfenstein includes only the shareware episode. OpenTyrian includes its freeware
2.1 game data. Prince includes upstream graphics/maps, and Cave Story includes
the original freeware English data with CRC-checked extraction of engine tables.
Source pins and archive hashes are recorded in `package/zcore-*/` files. Licenses
are installed under `/usr/share/zcore/licenses`. Mage's upstream repository has
no redistribution grant; its package is marked non-redistributable. This local
candidate must not be treated as a freely redistributable combined release.

## Candidate and RAM

The full games image and rebuilt cache-fix FPGA bitstream are now the default
in `build/images`. The previous release is preserved in
`build/images-before-ports`; `build/ports-images` retains the identical candidate
and its ongoing validation logs. Use the kernel and bitstream from the same
directory:

```sh
python3 scripts/reboot.py --reprogram --dry-run
python3 scripts/reboot.py --reprogram
python3 scripts/console.py --interactive
```

Log in as `root`, then run `games` or a game command. Upload time scales with the
kernel Image size at 115200 baud. Save/configuration files under `/root` live in
RAM and disappear on reboot. There is no persistent disk.

To restore the previous hardware/software pair for a boot, use
`python3 scripts/reboot.py --images build/images-before-ports --reprogram`.

The candidate Image is **18,596,328 bytes (17.73 MiB)** and the expanded
initramfs is **28,464,128 bytes (27.15 MiB)**. The four compressed game
archives total **5.02 MiB**. At 115200 baud, sending this Image alone takes about
**27 minutes** before protocol overhead.

The board has 64 MiB of SDRAM. Game archives remain compressed in the initramfs;
each launcher extracts only that game's assets into a private `/tmp/zcore-*`
directory and removes it on normal exit, Ctrl-C, or SIGTERM. Run one game at a
time. Decompression adds launch time and uses RAM temporarily. `kill -9` or a
process crash can leave temporary files: remove stale `/tmp/zcore-*` directories
before relaunching. Idle RAM and temporary game allocations are separate from
FPGA logic capacity; `grep -E 'MemTotal|MemFree|MemAvailable' /proc/meminfo` shows
current Linux memory availability. The combined candidate currently reports
**26,972 KiB (26.34 MiB) available after boot** in the RTL simulation. This is
headroom before loading a game, not a measurement of peak gameplay memory.

| Command | Executable in rootfs | Compressed assets | Loaded code/data/BSS/stack minimum |
| --- | --- | --- | --- |
| `wolf3d` | 1.33 MiB | 0.54 MiB | 1.54 MiB |
| `opentyrian` | 1.52 MiB | 3.50 MiB | 2.32 MiB |
| `mage-embler` | 0.89 MiB | 0.00 MiB | 2.05 MiB |
| `prince` | 1.71 MiB | 0.27 MiB | 2.22 MiB |
| `cavestory` | 3.24 MiB | 0.71 MiB | 3.96 MiB |

The loaded minimum excludes heap allocations, SDL surfaces/textures, timer
threads, unpacked files and allocator/page alignment. Game data is already part
of the resident root filesystem; only the selected game's temporary extraction
and runtime allocations are added during play. Many small files consume whole
pages, so temporary RAM use exceeds the sum of their file sizes.

The cache-fix FPGA uses **34,164 / 49,760 logic elements (69%)**, leaving
**15,596 (31%)**, and **162 / 182 M9K blocks**, leaving **20**. Software game
additions primarily consume SDRAM and image bytes rather than FPGA logic.
Quartus reports **29.82 MHz Fmax** and **−13.529 ns worst setup slack** against
the requested 50 MHz clock. The bitstream builds and fits, but timing is not
closed; physical playability and reliable operation at 50 MHz remain unverified.

## Build and validation

```sh
make configure
make userspace
make test
make test-games
make native-ports
make test-ports
make fpga
make ports-images
# Build the RTL model if needed; provide your local Verilator executable.
python3 hardware/run-linux-sim.py --build-only
make sim-ports
```

`make native-ports` uses the game checkouts under `games/` and the data
archives under `sources/games` (shareware and freeware data, not git repos),
plus a native C/C++ compiler and libpng development files. It builds host copies with the same SDL
backend and silent game adapters. `make test-ports` runs bounded gameplay,
changing VGA frames, actual serial events, Ctrl-C/SIGTERM, terminal restoration,
and invalid argument checks for all five engines using the exact compressed
assets installed in the target image. It also executes the four data-extracting
wrapper scripts with private host paths and checks that their temporary data is
removed and terminal settings restored after exit. Its Mage test executes the
assembled RV32 engine through a host-only integer instruction executor, with
callee-saved register assertions; that executor is never installed on the board.
Captures and logs live under `build/ports-host-tests`; previews are under
`build/game-ports/*-preview.png`.

Bounded checks inside Linux:

```sh
wolf3d --nowait --tedlevel 0 --frames 3
opentyrian --demo --frames 3
mage-embler --demo --frames 8
prince megahit 1 --frames 3
cavestory --demo --frames 4
snake --demo --seed 42 --frames 16
tetris --demo --seed 42 --frames 16
```

`--frames` counts actual gameplay updates, so the normal title screen must be
passed first. Wolf's `--tedlevel`, Prince's `megahit 1`, and the other ports'
`--demo` options enter gameplay directly. Tyrian plays its original recorded
demo; Mage automatically advances its original menus; Cave starts a normal new
game. Cave's opening fade/script still runs normally.

`make sim-ports` boots the complete candidate in the RTL CPU, launches all five
installed ports and Snake/Tetris, checks successful gameplay/frame markers and
exit statuses, checks the games menu and removal of temporary assets, and reads
memory availability after exit. It refuses mismatched/stale CPU models or FPGA
sources and sets simulation flags only after the complete run succeeds. This
can take hours on a host: the model executes every decompression, engine and
software rendering instruction. It does not validate physical VGA appearance,
UART control feel, SDRAM board timing, or actual frame rate.

The game work exposed a data-cache livelock when an older memory operation
refilled while a younger division held EX. The cache now updates its held
metadata on refill/forward completion. A regression reproduces the old failure;
CPU/cache/trap/counter regressions pass, and Snake/Tetris now complete 16 frames
and return to the Linux shell in RTL. The canonical earlier bitstream lacks
this fix and must not be substituted for the full ports candidate bitstream.

Snake and Tetris share one static SDL executable, with symlinks so its code is
stored once. `arcade` presents their graphical selector. Snake includes food,
growth, wall/body collisions and a full-board win. Tetris includes seven-piece
bags, next/ghost previews, rotation kicks, line scoring and gravity. Their native
rule tests use address/undefined-behavior sanitizers; integration tests cover
play/pause/restart/navigation, signal/write-error cleanup and terminal restore.

When a single port changes, a prior run can supply successful checks for the
other ports with `python3 scripts/sim-ports.py --prior-run build/ports-initial-check`.
Reuse requires identical installed binary, launcher and data archive bytes, plus
the same recorded CPU model and FPGA sources. Each inherited result records the
prior Image/log/model/file hashes. The current image still boots and runs every
changed port, the arcade games, menu, shell and temporary-directory checks.

Cave's bounded runs and signals now request the engine's normal shutdown. SDL
cleanup runs before the process exits, avoiding teardown from an exit callback
while the no-MMU C library holds its exit-handler lock. Native stop/input/cleanup
checks pass; the target retest remains in progress.
