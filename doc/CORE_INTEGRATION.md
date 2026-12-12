# What this tree keeps from the core

Z-Core owns the CPU. This repository owns the FPGA project, the peripherals, the boot ROM, the Quartus files, and the Linux sources in `software/linux`.

The core here is RV32IMAC. It has the compressed-instruction fetch buffer, the 16-entry return stack, 32 KiB two-way caches with 16-byte lines, the write buffer, and the four-entry miss buffer. Machine and User mode, `WFI`, `FENCE.I` and the User-mode performance counters stay as they are on this board.

Current fit and timing are in the [README](../README.md). Older notes in `build/` record earlier compiles. They are not the bitstream that is on the board now.

Run `make test-rtl` for the RTL suites. The test sources are under `tests/rtl/`.
