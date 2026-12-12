# Linux applications on Z-Core

The Oct 10 application image uses the existing corrected FPGA bitstream. All
programs are static RV32IMAC/ILP32 bFLT executables with 64 KiB stacks.
They use `-elf2flt=-r` to load PIC text and data together in RAM; the rootfs
hook rejects custom executables missing this flag.

## CPU and counters

`lscpu` is util-linux 2.40.2. `/proc/cpuinfo` reports the Z-Core vendor/model
names and the actual numeric `mvendorid`, `marchid`, and `mimpid` separately.
Numeric vendor ID 0 remains unassigned; no manufacturer ID is invented.

`perf` is a small **Z-Core counting frontend**, not the full upstream perf
distribution. It uses Linux `perf_event_open`, enable/disable ioctls, and reads;
the kernel supplies normal event accounting. Supported commands are `list` and
`stat`. Hardware has no overflow interrupt, so sampling and `record` are unavailable. `-u` selects hardware User-mode counters;
kernel-only counting is unavailable.

```sh
lscpu
perf list
zcore-counters
perf stat -e cycles,instructions,branch-misses -- dhrystone
perf stat -a -e cycles,instructions,icache-hits,icache-misses --timeout 1000
perf stat -a --mem -- pokeyellow-bin --headless --frames 600 --fps 0
```

`perf stat --mem` counts cycles, instructions and the 19 memory-system events
(13-31), then prints the means. It reports:
- MSHR lines in use (each a line read in flight or a line waiting to be
  installed) and loads waiting on them, how often a miss found no free entry,
  and how often a store waited behind an older load of its line;
- requests in flight per source (MSHR line fills, I-side fetches, D-side
  single reads, writes), the number issued, and mean bus cycles per request;
- AR stalls and single-port waits;
- CPU SDRAM waits on a full queue or behind LCD DMA.

These events count in every mode, so `-u` is refused for them. They need a
bitstream with the memory-system counters: on older bitstreams, reading
CSRs 13-31 raises an illegal-instruction exception.

`zcore-membench [kernel ...]` checks the memory-system counters on the
board. Each kernel warms up, reads counters 0-31 directly before and after
its timed loop, prints the means in the `perf stat --mem` layout plus a `RAW`
line, and compares the counts with values predicted from the cache geometry
(16-byte lines, 32 KiB 2-way caches, four MSHR line entries with four loads
each, four line reads in flight). The counters include the 100 Hz timer tick, which runs about 7,800
instructions and, once a kernel has evicted its lines, adds up to about 230
line requests per data source and 1,300 code lines. Count checks therefore
allow 3% plus 300 data and 1,500 code line requests and 10,000 instructions
per tick. Every kernel also checks invariants: at most 4 lines and 16 loads
in use per cycle, filled lines and line reads in flight at most the lines in
use, at most 2 I-side reads in flight, and at least 3 bus cycles per request. The program exits 1 if any check fails.

| Kernel | Loop | Predicted signature |
|---|---|---|
| `idle` | registers only | background rate |
| `resident` | 8 KiB load/store | no bus traffic |
| `chase1` | one dependent chain, random lines over 1 MiB | one line fill per load; MSHR ≤ 1 |
| `chase2`, `chase4`, `chase8` | independent chains | MSHR load and line means rise; at 8, MSHR full |
| `seqread` | one load per line, 8 lines ahead | one fill per line, MSHR ≥ 2 |
| `seqread4` | every word | one fill per line, 1-4 misses per line; loads of a line share an entry, so > 1.1 lines in flight |
| `seqwrite` | store every word | one line fill (MSHR) and one write-back per line; stores overlap |
| `rmw` | load, add, store | one fill and one write-back per line; stores never wait behind a load (their data comes from it) |
| `war` | load word 0, store word 1 of each line | one fill and one write-back per line; each store waits behind its line's pending load |
| `copy`, `add` | 256 KiB arrays, padded | line fills per source and destination, write-back per destination |
| `add-aligned` | arrays 256 KiB apart | conflict refetches (≥ 1.5× `add`) |
| `icache` | 64 KiB straight-line code | one I-side read per code line |
| `fencei` | dirty 32 KiB, FENCE.I | 2048 write-backs per FENCE.I |
| `fencei-half` | dirty 16 KiB, FENCE.I | 1024 write-backs; tick lines use the free way |
| `uncached` | timer register | one D-side read per load, short MMIO latency |

It needs one 1 MiB block. For clean numbers stop `oledmon` first
(`/etc/init.d/S50oledmon stop`).

Events are enabled and disabled separately, so their intervals differ by
system-call overhead. All are stopped before UART reporting.
The task measurement includes the frontend's launch/wait overhead. `-a` counts
the whole CPU, including idle, kernel activity, and other processes. Reads in
`zcore-counters` are system-wide snapshots since reset, not an atomic snapshot
of all counters at once. Each 64-bit read uses high/low/high retry.

| Raw event/CSR index | Event |
|---|---|
| 0 | cycles |
| 2 | instructions |
| 3 | icache-hits |
| 4 | dcache-hits |
| 5 | load-requests |
| 6 | store-requests |
| 7 | branch-misses |
| 8 | pipeline-flushes |
| 9 | icache-misses |
| 10 | memory-fetches |
| 11 | uncached-accesses |
| 12 | dcache-misses |

`dcache-misses` counts each cached demand load/store whose tag lookup misses
once, including write-buffer forwarding and stalled requests. Warm hits,
uncached MMIO, refill writes and cache maintenance do not increment it.

```sh
perf stat -e cycles,instructions,dcache-misses -u coremark
perf stat -e dcache-misses -- ptr-chase-quick
```

`-u` (or `--user`) excludes Machine-mode kernel execution using a separate
hardware counter bank. The standard counters continue to report total activity.
Retired instructions retain their originating privilege through the pipeline;
User-mode loads/stores retain it in MEM. The frontend's own User-mode launch/wait
work is still included. A kernel and bitstream with the new counter bank are
required together; the prior eleven-counter bitstream cannot run this kernel.

Event semantics follow the RTL's existing pulse inputs. `cpu/event=3/` and
`r3` also select raw event 3. Userspace read-only CSR aliases are enabled; no
userspace counter writes or privileged CSR access are enabled.

## Benchmarks

The main commands use original Linux/Unix sources wherever available:

| Command | Source and behavior |
|---|---|
| `coremark` | EEMBC CoreMark algorithms with its Linux port, calibrated runtime and CRC validation |
| `dhrystone` | Netlib Dhrystone 2.1, separate compilation, libc string routines and Unix process CPU timing |
| `whetstone` | Netlib C double-precision Whetstone 1.2; uses software floating point on RV32IMAC |
| `stream` | McCalpin STREAM 5.10, original double-precision kernels and numeric validation |
| `ptr-chase`, `wb3d` | Linux ports of the FPGA-specific memory/write-buffer stress tests |

Upstream copies and exact download hashes are in `userspace/benchmarks/original/SOURCES.json`.
Sources: [Dhrystone](https://www.netlib.org/benchmark/dhry-c),
[Whetstone](https://www.netlib.org/benchmark/whetstone.c),
[STREAM](https://www.cs.virginia.edu/stream/FTP/Code/stream.c).
The Dhrystone build updates old libc declarations for modern headers without
changing its timed loops. It uses `times()` and Linux's 100 Hz user accounting.

```sh
coremark
printf '1000000\n' | dhrystone
whetstone 100
stream
ptr-chase
wb3d
```

CoreMark must pass CRC validation and its 10-second minimum runtime for a valid
score. Dhrystone prompts for the iteration count; increase it if its duration
warning appears. Whetstone accepts a loop count and defaults to 1000; software
floating point can make this slow. Follow each original benchmark's reporting
rules and retain compiler settings with results.

STREAM uses its supported compile-time array-size setting: 131072 doubles per
array (1 MiB each), three arrays, 10 repetitions. Each array exceeds 20 times
this CPU's 32 KiB D-cache. `stream-quick` uses 16384 doubles per array for
bring-up only, below that recommended footprint, so do not publish its output
as a standard STREAM result.

The earlier FPGA adaptations (`fpga-dhrystone`, `fpga-whetstone`,
`fpga-stream` and their `-quick` versions), the three lmbench kernels, `lavat`
and `sdl-demo` are no longer installed, to save RAM. Their sources stay in
`userspace/`.

The FPGA stress-test ports use Linux-owned memory and libc I/O and return to
the shell. WB3D retains the original relative scratch layout, uses libc memory
routines, and checks all six phases without the endless VGA animation. Full
pointer chase retains its 8 MiB sweep; `ptr-chase-quick` allocates just 64 KiB.
The kernel permits contiguous allocations up to 32 MiB for large bFLT programs
and application heaps. Linux interrupts and scheduling contribute to elapsed cycle
measurements; these are Linux runs at the current 50 MHz board clock.

## Display and terminal programs

The SDL2 backend is described in [SDL2 backend, controls and validation](sdl2.md);
`touch-demo` exercises it with touch input.

The full games candidate adds `games`, `wolf3d`, `opentyrian`, `mage-embler`,
`prince`, `cavestory`, `arcade`, `snake`, and `tetris` using this same backend.
See [game controls, candidate loading, capacity and tests](games.md).

```sh
doom
doom --frames 2
doom -warp 1 1 -skill 3
top
htop
nano /tmp/example.txt
vim /tmp/example.txt
```

DOOM reads `/usr/share/doom/doom1.wad` through Linux. Its display backend writes
320x200 RGB332 frames to `/dev/zcore-vga`; the driver sends packed pixels to
the FPGA VGA registers. VGA remains the display output. WASD moves/turns,
space fires, E uses, Enter selects, Escape opens the menu, and Ctrl-C quits.
The Linux zone allocator requests 6 MiB, with a 3 MiB fallback, and exits
cleanly if allocation fails. This avoids requiring a contiguous 16 MiB physical
block for the previous 12 MiB request. WAD directory/cache tables also use the checked zone;
appending a WAD preserves existing entries and override order. The repair is
installed and verified on the board, including a start with no 16 MiB block
available; see `HANDOFF.md` for hashes and evidence.

Controls are read from the interactive UART terminal while the picture stays
on VGA. UART supplies characters rather than key-release events, so each key
automatically releases after four game tics (about 114 ms); keyboard repeats
extend it. The current input backend keeps one control key active at a time.
Number keys select weapons and Tab toggles the map. Sound and networking remain disabled. Eight-byte WAD-name lookups reserve a
terminator so uppercase conversion cannot overwrite the stack. `--frames N` exits after N frame writes. `-warp 1 MAP` starts a shareware
map directly; `-skill 1..5` chooses difficulty.

Nano 8.2 uses its tiny build. Vim 9.1.0145 uses its tiny build, with no runtime
syntax files; a minimal defaults.vim supplies basic startup settings. Its link disables relaxation to prevent absolute calls near
address zero in relocated bFLT code. htop 3.3.0 is static; optional fork-based external helpers
(lsof, strace, systemctl) are unavailable. Normal process viewing works.
Terminal programs use ANSI escape sequences, so watch them through the
interactive console, not through a tailed log. UART throughput and the
one-byte RX register constrain refresh rate and input. Transmit bursts send
up to 16 bytes within a 1.5 ms budget, with the 5 ms polling interval retained.

```sh
python3 scripts/console.py --interactive
```

The login profile sets `TERM=xterm-256color` and an 80x24 screen. Change it
with `stty rows N cols N` if needed. Ctrl-] disconnects without stopping Linux.

## Rebuild

```sh
make configure
make -C build/buildroot zcore-apps-rebuild
make -C build/buildroot busybox-reconfigure
make userspace
```

After kernel driver edits, run `scripts/prepare-kernel.py` on the Buildroot
kernel tree and `make -C build/buildroot linux-rebuild` before the final build.
The rootfs post-build hook verifies bFLT files and sets the stack size.

## Board verification (2026-10-10)

The final image boots on the DE10-Lite. All 11 perf events, task counting,
CoreMark validation (100 iterations/sec), top, nano/Vim saves, htop/lavat screens
and quit keys passed. DOOM wrote 100 gameplay frames and returned to Linux;
the user confirmed gameplay is visible on VGA. Original benchmark results and
image hashes are recorded in `HANDOFF.md`; logs are in
`logs/2026-10-10-linux-tools/gameplay-images/`.

The subsequent DOOM repair is installed from `doom-zone-metadata-images/`. Four
100-frame runs passed, including E1M1/E1M9, a 6 MiB zone with no 16 MiB block
available, and normal attract-mode startup after memory pressure was removed.
Full 8 MiB pointer chase, top, perf/sleep and return to the shell also passed.
The 3 MiB fallback rendered all nine maps in native 32-bit host tests; it was
not forced on the board. The user confirmed moving gameplay on VGA.

Hardware timing is not closed at 50 MHz. One nonfatal timekeeping adjustment
and 73 ms hrtimer warning occurred during htop. The following 1-second perf
check agreed with the 50 MHz cycle counter and the shell remained responsive;
the warning's cause remains unresolved.
