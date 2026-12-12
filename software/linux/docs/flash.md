# Power-on boot and persistent storage

The stock DE10-Lite can retain the FPGA configuration in internal configuration
flash (CFM). It cannot retain the current Linux system there. The Linux-capable
SOF still contains a UART upload ROM: converting that SOF to a POF does not add
the Linux Image to it. SDRAM loses the uploaded kernel and all writable files
when power is removed.

The current Image contains the kernel and initramfs, including DOOM and the
applications. It is 8,700,392 bytes (8.30 MiB), or 6,730,205 bytes with gzip
(6.42 MiB). The 10M50 has 65,536 bytes of dedicated UFM. Its maximum user flash
capacity, including repurposed CFM in other configuration modes, is 753,664
bytes (736 KiB). The current `SINGLE IMAGE WITH ERAM` mode uses CFM for
configuration and initialized block RAM, leaving the dedicated 64 KiB UFM.
The generated recovery POF map confirms UFM at byte addresses
`0x00002000..0x00011fff`.

Sources: [Altera flash sector layout and capacities](https://docs.altera.com/r/docs/683689/current/embedded-design-handbook/intel-max-10-fpga-on-chip-flash-description),
[Altera POF generation procedure](https://docs.altera.com/r/docs/683865/current/max-10-fpga-configuration-user-guide/generating-.pof-using-convert-programming-files),
and [Terasic board documentation](https://www.terasic.com.tw/cgi-bin/page/archive.pl?Language=English&No=1021&PartNo=4%2F1000).

## Automatic Linux boot

An external storage device is needed to preserve this Linux image and useful
writable folders. A 3.3 V SPI NOR device with at least 16 MiB can hold this
release; 32 MiB gives more room for kernel updates and persistent data.
A microSD module provides much more space. The actual module and wiring must be
identified before selecting GPIO pins, adding a controller and producing a
matching bitstream.

The intended path is: internal CFM configures the Linux-capable FPGA; a small
automatic startup routine copies the Image, DTB and entry shim from external
storage into SDRAM; it runs FENCE.I and enters Linux. That startup routine can
replace the interactive UART upload ROM. Some startup logic is still necessary
because the CPU resets at ROM address zero and SDRAM is empty after power-on.
No interactive bootloader or host upload would be needed.

For SPI NOR, separate read-only boot-image and writable data partitions, expose
them through Linux MTD, and mount a flash filesystem at `/persist`. For microSD,
use a boot partition plus a writable filesystem mounted at `/persist`. Selected
directories can then live there or be bind-mounted from it. This controller,
startup path and Linux storage support are not implemented yet: no external
storage model or GPIO wiring has been supplied.

Small settings could instead use the dedicated UFM. That requires the MAX 10
On-chip Flash IP, an AXI-to-Avalon interface, a Linux MTD driver and a suitable
data format. The current RTL and kernel do not expose UFM. With two 32 KiB erase
sectors it is better suited to a small redundant settings store than general
folders. Configuration CFM must remain outside Linux's writable storage.

## Existing UART recovery POF

These commands prepare an optional recovery configuration. They do not create
the requested standalone Linux boot system. The `.sof` remains available for
temporary JTAG loading and bare-metal UART debugging.

```sh
# quartus_pgm must be on PATH
make flash-status
make flash-recovery
python3 scripts/flash.py program-recovery --dry-run
```

The offline conversion creates `build/flash/Z-Core-uart-recovery.pof`, its
Quartus memory map, and a checksum metadata file. Conversion was checked with
Quartus 25.1: zero errors and warnings. No flash programming was performed.
The metadata explicitly says `contains_linux: false`.

Only if you want the current UART upload configuration to be the power-on
default, run:

```sh
python3 scripts/flash.py program-recovery
```

This programs and verifies the internal flash through USB-Blaster. It replaces
the existing configuration and Linux still needs uploading after power-on.
It does not add persistent folders. The script verifies its POF checksum before
programming and does not enable verify protection or encrypted-only operation.
Temporary JTAG loading of a debugging SOF leaves CFM unchanged; a power cycle
reloads the configuration stored in CFM.

## Local Linux tooling

The normal workflow consumes the sibling `../Z-Core-FPGA` repository for the
Quartus project, RTL, SDRAM IP and boot ROM. `Z-Core-Linux` owns Linux software
and integration tooling; `Z-Core` owns standalone CPU development. Build output
directories are snapshots, not independently maintained RTL sources.

| Task | Local entry point |
|---|---|
| Fetch pinned kernel, Buildroot and application sources | `scripts/fetch.py` / `make fetch` |
| Configure and build the Linux system | `make configure userspace images` |
| Patch the kernel and prepare/build applications | `scripts/prepare-kernel.py`, `prepare-apps.py`, `build-apps.py` |
| Finalize and validate userspace | `scripts/finalize-rootfs.py`, `verify-build.py` |
| Check/compile Quartus sources | `scripts/build-fpga.py` / `make fpga-check fpga` |
| Rebuild the debugging UART ROM | `make -C ../bootloader` |
| Convert the ROM ELF to MIF byte lanes | `../../scripts/elf2hex.py` |
| Test the local FPGA RTL | `scripts/test-rtl.py` / `make test-rtl` |
| Simulate the Linux Image | `hardware/run-linux-sim.py` / `make sim-linux` |
| Plan/upload Linux and recover FPGA | `scripts/boot.py`, `upload.py`, `reboot.py` / `make boot-plan boot` |
| Interactive UART | `scripts/console.py` / `make console` |
| Inspect flash and prepare recovery configuration | `scripts/flash.py` |

`hardware/run-sim.py fpga SUITE` delegates to the current FPGA integration tests.
The historical RTL patching/staging workflow is retired; make hardware changes
in `../Z-Core-FPGA`.

`make fpga` snapshots `../Z-Core-FPGA` into `FPGA_OUT` (default:
`$BUILD_OUT/fpga-lcd-dma-linux`) and compiles there.
It records source hashes and the source repository, and does not replace the
matched upload bundles until image staging. Host builds need Quartus/compiler
tools and the pinned upstream sources fetched by `make fetch`.
