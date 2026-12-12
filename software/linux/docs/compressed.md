# RV32IMAC image conversion

The active target is `rv32imac_zicsr_zifencei`, soft-float ILP32, no MMU.
C refers to RISC-V compressed instructions. The upload format remains a raw
Linux `Image` with an embedded initramfs.

The compressed CPU implementation matches local Z-Core `main` commit
`6f0bbc5` (2026-10-31). The integration retains this Linux project's M/U
privilege rules, coherent FENCE.I, performance counter banks, held D-cache
refill fix, FPGA PMA map and peripherals. The two new RTL modules are
`z_core_decompressor.v` and `z_core_fetch_buffer.v`; the branch predictor
and saved exception PCs support halfword addresses.

Both Buildroot defconfigs enable `BR2_RISCV_ISA_RVC`; the kernel enables
`CONFIG_RISCV_ISA_C`. Explicit application flags, Pokémon's Makefile adapter,
the DTB and entry shim also target C. The UART boot ROM uses RV32IMC.
Fixed-PC architecture test programs and the host-only Mage instruction
interpreter retain fixed-width test instructions where their checks require it.

An existing RV32IMA Buildroot tree needs a complete clean rebuild: changing
only kernel flags leaves the C library, compiler runtime and programs stale.
The previous configurations, RTL and upload bundles are saved in
`$BUILD_OUT/rv32imac-backup/`.

```sh
make configure
make userspace
make fpga
make images
make configure-poke
make poke-image
make poke-images
```

`make images` and `make poke-images` package the new bitstream on every run,
check its source manifest, verify C in the kernel configuration and ELF flags,
and inspect kernel, libc, and BusyBox disassembly for actual compressed instructions.
Each bundle includes `manifest.json` and `SHA256SUMS`. The in-project
`build/images/` and `build/poke-images/` paths link to the active bundles on
the build store.

Build and validation logs are under
`$BUILD_OUT/rv32imac-logs/`.
Physical board validation remains separate from RTL simulation and Quartus
compilation; neither establishes 50 MHz timing closure.

The regular bundle needs a longer UART-idle allowance while unpacking its
larger initramfs. The launcher and compressed-image checks use six billion
idle cycles; the Linux launcher allows eight billion total cycles.
`make sim-linux` stops at the login prompt. The first regular smoke run reached
its old idle watchdog during unpacking; that log is retained as
`regular-first-run-idle-limit.log`.

## Completed build and validation (2026-10-31)

| Active bundle | Previous Image bytes | RV32IMAC Image bytes | Reduction |
| --- | ---: | ---: | ---: |
| `images` | 18,711,144 | 17,506,924 | 6.4% |
| `poke-images` | 10,068,584 | 9,118,316 | 9.4% |

Both bundles passed kernel boot, login and BusyBox execution on the integrated
RTL. The regular bundle rendered two SDL2 frames and ran four Snake frames;
the Pokémon bundle rendered one headless frame and exited successfully.
Disassembly checks found 336,480 compressed kernel instructions, 58,877 in
libc.a and 90,747 in BusyBox in each build. All 28 host tests passed. Local
RTL checks passed for the core, traps, Linux architecture, write-buffer
liveness, counters, User counters, held cache refill, compressed execution,
exhaustive decompression, and fetch buffering.

The matching Quartus bitstream compiled successfully and uses 35,148 of
49,760 logic elements. Its worst setup slack at 50 MHz is **-19.297 ns**;
timing closure and physical board verification remain outstanding. No board
programming or UART upload was performed.

The entry ELF drops local symbols so its checksum is reproducible; the raw
entry binary is unchanged by this normalization. Published bundles include
the successful simulation log and commands, with the log digest and model
source/binary hashes in the manifest. The initial regular simulation hit the
old UART-idle limit; the rerun completed successfully at 1,972,048,680 cycles.
