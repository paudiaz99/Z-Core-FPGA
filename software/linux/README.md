# Z-Core + Linux

Boot Linux on the DE10-Lite, program its FPGA, or run Z-Core in simulation.
These sources live in the FPGA repository at `software/linux`. The Quartus
project is two directories up. CPU development stays in the Z-Core repository.
Run the commands below from `software/linux`.

Z-Core runs RV32IMAC Linux in M-mode with U-mode applications, no MMU, and
64 MiB of SDRAM. Kernel, userspace, entry shim, and UART boot ROM use the
RISC-V C extension (16-bit compressed instructions). The Linux `Image` includes
the root filesystem and programs; it remains the raw Linux Image format.

- [Boot Linux on the board](#1-boot-linux-on-the-board)
- [Upload only the FPGA bitstream](#2-upload-only-the-fpga-bitstream)
- [Simulate Linux](#3-simulate-linux)
- [Simulate a bare-metal binary](#4-simulate-a-bare-metal-binary)
- [Build the Linux images and bitstream](#5-build-the-linux-images-and-bitstream)

## 1. Boot Linux on the board

You need the powered DE10-Lite, USB-Blaster connection, connected 3.3 V UART,
Python 3, `fuser` (the Ubuntu `psmisc` package), and Quartus Programmer.
The default serial device is `/dev/ttyUSB0`, at 115200 baud.

**Step 1: make Quartus available.** If it is already in your PATH, skip this.
Adjust the installation path if your version is different:

```sh
# quartus_pgm must be on PATH
```

**Step 2: check the files.** The default full games image is in `build/images/`.
It includes Wolfenstein 3D, OpenTyrian, Mage Embler, SDLPoP, Cave Story,
Snake/Tetris and DOOM. The active regular and Pokémon bundles require the matching compressed-capable
FPGA bitstream. Physical verification and 50 MHz timing closure remain pending.

```sh
ls build/images/{Z-Core.sof,Image,vmlinux,entry.bin,zcore.dtb}
python3 scripts/reboot.py --reprogram --dry-run
```

If files are missing, follow [the build steps](#5-build-the-linux-images-and-bitstream)
first. The dry run checks the Linux files and prints the plan without accessing
hardware. Use the kernel and bitstream from the same release.

**Step 3: close any serial terminal, then program and boot.** Exit this project's
interactive console with **Ctrl-]** before starting:

```sh
python3 scripts/reboot.py --reprogram
```

This loads `build/images/Z-Core.sof` through USB-Blaster, resets the CPU,
uploads Linux over UART, and waits for `zcore login:`. Upload defaults to
115200 baud. Optional `--upload-baud 312500` provides faster transfers on the
tested adapter; see [boot procedure](docs/boot.md). Capture stops at login,
with a two-minute timeout.
The script prints progress and a `tail -f .../boot-run.log` command you can use
in another terminal.

For a different serial device:

```sh
python3 scripts/reboot.py --reprogram --port /dev/ttyUSB1
```

**Step 4: connect to Linux** after the upload script finishes:

```sh
python3 scripts/console.py --interactive
```

Press Enter if the prompt is not visible. Log in as `root`, with no password.
The network startup `FAIL` is expected in this image, which has no networking
support; the UART login still works.
Then try:

```sh
uname -a
lscpu
top
games
perf stat -e cycles,instructions,dcache-misses -u coremark
```

Ctrl-] closes the console and leaves Linux running. Use `--port /dev/ttyUSB1`
on the console command too if you changed the port.

To reset and upload again while the matching bitstream is already loaded:

```sh
python3 scripts/reboot.py
```

Pre-conversion images and RTL are retained under
`$BUILD_OUT/rv32imac-backup/` for rollback.

## 2. Upload only the FPGA bitstream

With Quartus in PATH and USB-Blaster connected:

```sh
quartus_pgm -c "USB-Blaster" -m JTAG -o "p;build/images/Z-Core.sof"
```

This configures the FPGA and starts the UART upload ROM. To boot Linux afterward,
run `python3 scripts/reboot.py`, then connect with the console command above.
The `.sof` contains the CPU hardware; Linux is uploaded separately.

To run a **bare-metal program on the board** instead, close the serial console
and upload a raw binary linked at `0x1000`:

```sh
python3 scripts/upload.py /dev/ttyUSB0 path/to/program.bin --base 0x1000 --reset --reset-line break
```

For a program linked in SDRAM, change `--base` to `0x10000000`. Add `--entry`
if its entry differs from its load address. The uploader displays program output;
Ctrl-C disconnects. The [example below](#4-simulate-a-bare-metal-binary) produces
`build/baremetal/hello.bin`, which can also be uploaded with this command.

JTAG `.sof` programming is temporary and is lost at power-off. Automatic
power-on Linux and persistent folders still need external storage integration;
see [flash and persistence](docs/flash.md). The available recovery `.pof` contains
only the FPGA/UART recovery configuration and does not contain Linux.

## 3. Simulate Linux

No board, UART, or Quartus is needed. Install Verilator, GCC/G++, and make.
On Ubuntu/Debian:

```sh
sudo apt install verilator build-essential
```

Boot the existing Linux image on the local CPU/cache RTL:

```sh
python3 hardware/run-linux-sim.py --images build/images --stop-on 'zcore login:'
```

UART output appears in your terminal. The first run compiles the simulator into
`build/linux-sim/`; later runs reuse unchanged generated files. This command
stops successfully at the login prompt and fails if the cycle budget expires
before reaching it. Simulation can take several minutes or longer, depending
on your computer. Console output can pause while the initramfs is unpacked.

To log in and run commands automatically, create a text file with one command
per line. Its first line must be `root`:

```sh
mkdir -p build
cat > build/sim-commands.txt <<'COMMANDS'
root
uname -a
perf stat -e cycles,instructions,dcache-misses -u ls /
printf 'SIM_%s\n' DONE
COMMANDS
python3 hardware/run-linux-sim.py --commands build/sim-commands.txt --stop-on 'SIM_DONE'
```

Commands are sent after login/shell prompts, with paced characters like the
hardware console. This is a scripted UART, not an interactive terminal.

Useful options:

| Option | Purpose |
|---|---|
| `--cycles 16000000000` | Increase the simulated cycle budget for longer workloads |
| `--latency 8` | Change the AXI read response delay; default is 3 cycles |
| `--build-only` | Compile the simulator without running it |
| `--verilator /path/to/verilator` | Select a Verilator executable |
| `--rtl /path/to/rtl` | Use another compatible CPU/cache source tree |

CPU execution samples are written to `build/images/sim-trace.log` (or the
selected image directory). To save terminal output:

```sh
python3 hardware/run-linux-sim.py --stop-on 'zcore login:' > build/linux-sim-uart.log 2>&1
```

The simulation uses the actual FPGA CPU/cache RTL with modeled RAM, UART, and
timer. It does not model SDRAM pins, clock crossings, VGA display, or FPGA timing;
DOOM/SDL graphics are not displayed by this harness.

## 4. Simulate a bare-metal binary

Use the same simulator with `--binary`. You need a **raw `.bin` compiled for
RV32IMAC/ILP32**, linked at the address you pass as `--base`. ELF executables and
Linux bFLT programs are not accepted as bare-metal images.

For an existing program linked at `0x1000`:

```sh
python3 hardware/run-linux-sim.py --binary path/to/program.bin --base 0x1000
```

For an SDRAM program linked at `0x10000000`:

```sh
python3 hardware/run-linux-sim.py --binary path/to/program.bin --base 0x10000000
```

The entry address defaults to the load address. Use `--entry 0x...` if your
program starts elsewhere inside the binary. Available memory is BRAM
`0x00000000`–`0x00003fff` and SDRAM `0x10000000`–`0x13ffffff`.
The program must initialize its own stack and runtime. The harness preloads the
binary and jumps to it; it skips the UART upload protocol.

**Try the bundled example.** Set `CROSS` to your bare-metal toolchain prefix
(`riscv32-unknown-elf-` on this machine). An installed
`riscv64-unknown-elf-` toolchain that supports RV32 can also be used:

```sh
CROSS=riscv32-unknown-elf-
mkdir -p build/baremetal
"${CROSS}gcc" -march=rv32imac_zicsr_zifencei -mabi=ilp32 -nostdlib -nostartfiles -Wl,--build-id=none -T hardware/examples/hello.ld -o build/baremetal/hello.elf hardware/examples/hello.S
"${CROSS}objcopy" -O binary build/baremetal/hello.elf build/baremetal/hello.bin
python3 hardware/run-linux-sim.py --binary build/baremetal/hello.bin --base 0x1000 --stop-on Z_CORE_BAREMETAL_OK
```

Expected output: `Z_CORE_BAREMETAL_OK`. This example checks BRAM and SDRAM
reads/writes and prints over the modeled UART. If you already built the local
Buildroot toolchain, you can instead set
`CROSS="$PWD/build/buildroot/host/bin/riscv32-buildroot-linux-uclibc-"`.

Bare-metal runs default to 10 million cycles. Add `--cycles 100000000` for a
longer run. Without `--stop-on`, reaching the cycle limit just ends simulation;
it does not prove your program succeeded. With `--stop-on TEXT`, the run succeeds
only after that UART text appears. Trace output is `build/linux-sim/sim-trace.log`.

## 5. Build the Linux images and bitstream

Skip this section to use the existing prepared files. Source builds need several
GiB of free disk space. Linux 6.12.10 and Buildroot 2025.02.1 are pinned for this port.

On Ubuntu/Debian, install the host build dependencies:

```sh
sudo apt install build-essential python3 binutils patch tar gzip bzip2 xz-utils cpio perl rsync file wget flex bison bc pkg-config libssl-dev device-tree-compiler psmisc
```

Python needs `tarfile` extraction-filter support; the distro Python 3.10.12 used
here supports it.

Build the toolchain, applications, kernel, and complete Linux image:

```sh
make fetch
make configure
make userspace
make fpga
make images
make test
make boot-plan
```

`make configure` restores the checked-in Buildroot configuration. Run it
intentionally if you have customized that configuration. `make images` stages the regular bundle in
`$BUILD_OUT/images/`, with links in `build/images/`.
It checks the FPGA source hashes and replaces the bundle's bitstream with the
matching RV32IMAC build from `$(FPGA_OUT)`; build it first with `make fpga`.
Changing ISA requires a clean Buildroot rebuild, including the toolchain and
all libraries: run `make -C sources/buildroot-2025.02.1 O=/path/to/output clean`
before configuring an existing RV32IMA output directory.

### Minimal Pokémon Emerald image

`configs/zcore_poke_defconfig` builds a spare image focused on the native RV32
Pokémon Emerald port: BusyBox, SDL2, the game, OLED monitor/diagnostic, and
the Z-Core `perf` counting frontend, without the other game ports or large
utilities. It configures into its own output directory so the
combined games image is left untouched:

```sh
make configure-poke
make poke-image
make poke-images
```

`make poke-image` runs `scripts/verify-build.py` against `build/buildroot-poke`.
The Image and `rootfs.cpio` land in `$(POKE_BUILDROOT)/images/` (default
`$BUILD_OUT/buildroot-poke/images/`). Run
`make poke-images` to stage the upload bundle and `make boot-poke` to boot it.
The compressed port needs about 13.6 MiB of resident RAM plus library allocations.
See [the port guide](docs/RISCV_RV32_PORT.md) and
[the current hardware handoff](POKEMON-OLED-HANDOFF.md) for validation status.

Build the Quartus project two directories up, with Quartus in PATH:

```sh
make fpga-check
make fpga
```

The default new bitstream is `$BUILD_OUT/fpga-lcd-dma-linux/output_files/Z-Core.sof`. To program it and
upload the Linux image:

```sh
python3 scripts/reboot.py --reprogram --bitstream $BUILD_OUT/fpga-lcd-dma-linux/output_files/Z-Core.sof
```

For CPU/cache regression checks, install Icarus Verilog and use:

```sh
sudo apt install iverilog
make test-rtl
```

The FPGA design currently does not meet its 50 MHz timing constraint, despite
previous successful hardware boots. The counter release passed Quartus and Linux
RTL simulation; its hardware verification remains separate.

Compressed build and migration details: [RV32IMAC conversion](docs/compressed.md).

More details: [boot and troubleshooting](docs/boot.md),
[applications and benchmarks](docs/applications.md), [SDL2](docs/sdl2.md),
[game ports and controls](docs/games.md),
[native RV32 Emerald port](docs/RISCV_RV32_PORT.md),
[hardware requirements](docs/hardware.md), [port design](docs/port.md), and
[artifact history and handoff](HANDOFF.md).

LCD video now prefers native-buffer SDRAM DMA and hardware pixel conversion while retaining VGA. See
[Linux LCD driver](docs/lcd.md) and [native-buffer DMA](docs/lcd-dma.md) for buffer ownership, game
paths, display selection, benchmarks and validation.
