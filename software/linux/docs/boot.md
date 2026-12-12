# Build and boot procedure

The hardware session and exact tested artifacts are recorded in
[HANDOFF.md](../HANDOFF.md). Check [hardware requirements](hardware.md) before
using the commands below on another bitstream.

## Image layout

| Address | Content | Bounds |
|---|---|---|
| `0x00000000` | Existing BRAM bootloader | 16 KiB; never overwritten by upload |
| `0x10000000` | Linux Image, embedded initramfs, then BSS/runtime RAM | Kernel including BSS must end before `0x13fe0000` |
| `0x13fe0000` | Entry shim | Up to 64 KiB |
| `0x13ff0000` | External DTB | Up to 64 KiB |

The upper 128 KiB is reserved in the DT. The bootloader receives three segments
(maximum supported is eight), verifies additive payload checksums, evicts its
D-cache and drains buffered stores, then calls the supplied entry address.
The shim disables interrupts and the board timer, synchronizes instruction
fetch, sets `a0=0`, `a1=0x13ff0000`, and jumps to the Image at `0x10000000`.
Linux establishes its own stack, trap vector, BSS and memory allocator.
There is no OpenSBI, U-Boot, SD card, external initrd, or PLIC dependency.

`boot.py` checks ELF class/ABI/entry, all load segments including BSS, matching
Image bytes, the Linux image header, DTB magic/length, and shim bounds. It prints
segment hashes and the exact uploader command. The checks do not establish
hardware readiness, full DT semantics, or runtime correctness.

## Plan without hardware access

```sh
make boot-plan
# The local scripts/upload.py is the default; override the port as necessary:
python3 scripts/boot.py --port /dev/ttyUSB0
```

## FPGA programming

The authoritative Linux-capable Quartus project is in `../Z-Core-FPGA`.
Linux's build tools snapshot that repository into `FPGA_OUT` and compile there;
this repository does not maintain a separate RTL tree. Override the sibling
checkout with `ZCORE_FPGA_DIR=/absolute/path/to/Z-Core-FPGA` when necessary:

```sh
# quartus_pgm must be on PATH
make fpga-check
make fpga
# Hardware operation, using the newly built SOF:
quartus_pgm -c "USB-Blaster" -m JTAG -o "p;$BUILD_OUT/fpga-lcd-dma-linux/output_files/Z-Core.sof"
```

Rebuild the UART recovery ROM with
`make -C ../bootloader all`, then run `make fpga` to include
the new MIFs. Linux uploads do not require changing those MIFs. The build keeps
its output separate from the current matched release in `build/images/`.
For power-on configuration and the Linux storage limit, see
[flash and persistent storage](flash.md).

## Reset and Linux upload

```sh
# One command: validate, UART reset, upload, and wait for Linux login.
./scripts/reboot.py
# Validate/show the plan without touching hardware:
./scripts/reboot.py --dry-run
# Force reloading the matching FPGA bitstream before uploading:
./scripts/reboot.py --reprogram
# Optional faster upload, verified on the local PL2303 adapter:
./scripts/reboot.py --upload-baud 312500

# HARDWARE SESSION ONLY: resets the CPU, uploads, then records the console.
python3 scripts/boot.py --uploader scripts/upload.py --execute --capture 120
```

`reboot.py` checks that the UART is free, copies the exact image to a dated
directory under `logs/reboot/`, and prints the log path for `tail -f`. Exit your
interactive console with Ctrl-] before running it. It uses the local uploader
at 115200 baud. If UART reset gets no bootloader sync response, it reloads the
matching `build/images/Z-Core.sof` through USB-Blaster
and retries once. A payload/checksum failure stops the script. Success requires
the Linux login prompt during capture. Capture ends when the complete prompt
arrives, releasing the UART immediately.
The default `build/images` now includes all five game ports, Snake/Tetris and
DOOM. Its 17.73 MiB Image takes roughly 27 minutes to upload. The previous
release is preserved in `build/images-before-ports`; select it with
`--images build/images-before-ports --reprogram` to use its matching bitstream.
The twelve-counter/User-mode PMU requires the new kernel and bitstream together.
Run `./scripts/reboot.py --reprogram` when moving from the older release.
The games candidate fits in Quartus, but 50 MHz timing remains unclosed. Its
Cave Story target retest is still running, and physical verification is pending.
Use `--images`, `--port`, `--capture`, or `--log-dir` to override defaults;
`--bitstream`, `--quartus-pgm` and `--cable` configure FPGA recovery.

The upload wrapper delegates to `scripts/upload.py --reset --reset-line break`.
A reset is necessary before every upload because ROM listens only at startup.
UART BREAK is implemented outside the CPU; it also works when CPU software hangs.
DTR and RTS reset are supported via `--reset-line dtr` / `rts` only when wired
as documented in the FPGA repository. Do not run another serial terminal
concurrently with the uploader. Opening a serial device can itself affect modem
lines, which is why even opening the port is excluded from dry runs.

The default remains 115200 baud. Optional `--upload-baud 312500` uses an exact
50 MHz FPGA divisor of 10; the local PL2303 adapter reports 312703 baud (0.065%
error). A 64 KiB upload passed bootloader checksums and a target-side FNV check.
The host returns to 115200 for Linux. Early console text can be unreadable
until the kernel UART driver restores its divisor. Do not use uploader `--fast`:
the 50 MHz divisor cannot produce 460800 accurately. Allow roughly 91 seconds
per MiB at 115200, or 34 seconds at 312500, plus protocol delays.
`--capture` is the maximum console observation time **after** the
upload; `build/images/uart.log` captures it. The JSON upload manifest records
exact payload hashes.

## Expected milestones

1. ROM banner, SDRAM BIST PASS, handshake and all segment checksums accepted.
2. Linux early console and correct RAM range (64 MiB less reservations).
3. `zcore-timer` clocksource, progressing jiffies, and `ttyZC0` console handover.
4. `Run /init as init process`, then `Z-Core no-MMU Linux: userspace reached`.
5. BusyBox init/getty, hostname `zcore`, and a root login shell (development-only
   default Buildroot account; no network configured).
6. Manually type `uname -a`, `cat /proc/meminfo`, `cat /proc/interrupts`, and
   `sleep 1`. Verify timer counts and repeat commands to exercise executable
   loading and scheduling. Avoid paste: the UART has no RX FIFO/IRQ.

The Oct 10 hardware session passed these milestones and root shell checks.
Exact artifacts and the remaining timing limitation are recorded in the handoff.
To interact with the running shell without resetting it:

```sh
python3 scripts/console.py --interactive
```

Input is paced at 30 ms per character; Ctrl-] exits and leaves Linux running.

## Run the actual Image in RTL simulation

With Verilator installed, use the Linux-capable RTL from `../Z-Core-FPGA`:

```sh
python3 hardware/run-linux-sim.py --images build/images > build/linux-sim-uart.log 2>&1
```

The harness preloads the Image, entry shim and DTB, starts the CPU through a
two-instruction ROM jump, and models AXI RAM, UART TX and the board timer. It uses
the FPGA I-cache and D-cache RTL with their actual 4096-entry depths. Execution
samples go to `sim-trace.log` inside the image directory. `--latency` changes AXI
read latency, and `--cycles` sets the cycle limit. UART TX models the fixed
115200 baud frame delay. `--commands FILE` provides paced UART input, with each
line sent after a login/shell prompt (the first line should be `root`). The RX
model has a one-byte holding register. SDRAM, CDC, VGA scanout, and physical
timing are not modeled; hardware validation is still required.

Use `--stop-on 'zcore login:'` to stop at login and report a failure if the cycle
budget expires first. The same harness accepts raw bare-metal binaries through
`--binary FILE --base ADDRESS`, with an optional `--entry ADDRESS`. See the
[README](../README.md#4-simulate-a-bare-metal-binary) for a working example and
the memory layout. Bare-metal traces go to `build/linux-sim/sim-trace.log`.

The smaller liveness regression replays the full write-buffer/store-miss/stalled
jump state observed in Linux. It checks that older buffered stores reach RAM,
the blocked store completes, and the pipeline advances:

```sh
python3 hardware/run-sim.py core stall
python3 hardware/run-sim.py fpga stall
```

| Symptom | Check |
|---|---|
| No upload sync | Correct port, bitstream with BREAK reset, ROM listening after reset |
| ROM BIST fails | Resolve SDRAM/CDC integrity before Linux diagnosis |
| Jump followed by no Linux output | Coherent FENCE.I, atomics, correct entry/DTB, UART clock |
| Illegal instruction near idle | WFI support |
| Timer stalls | Control=0x0b, MTIP wiring, comparator ordering, actual 50 MHz clock |
| Crash on first userspace syscall | U-mode/MPP/MRET/ECALL cause and interrupt privilege semantics |
| First executable works, later crashes | D-cache/I-cache synchronization and reservation handling |
| Missing typed characters | One-byte RX register, polling latency, console TX masking interrupts |
