The LCD path now reads the game's native draw buffer through a read-only SDRAM
DMA master. Doom/Mage retain indexed pixels, Pokémon retains BGR555, and SDL
retains RGB565. The FPGA performs palette lookup and conversion directly into
the existing LCD queue. There is no intermediate framebuffer, kernel pixel
copy, CPU packing pass or destination-memory DMA write. VGA and packed MMIO
remain available.

`ZCORE_LCD_PRESENT` keeps its synchronous ABI. The caller must leave source
pixels unchanged until it returns. The driver validates the complete readable
NOMMU VMA range, including the containing words needed for unaligned edges,
and holds the mapping lock through completion. DMA addresses are constrained
to SDRAM, excluding the upload/DTB reservation. The hardware independently
checks dimensions, pitch, format and SDRAM extent and latches configuration at
START. Palette storage is 512 bytes; changing the active file or its palette
reloads it before submission.

This CPU's implemented FENCE.I cleans its entire write-back D-cache and drains
the write buffer before completing. The driver uses that specific Z-Core
contract before START. A generic RISC-V FENCE.I or the current generic DMA API
on this port is insufficient. Read-only DMA requires no completion-time cache
invalidation. The existing CPU/cache implementation is preserved.

The transport reuses Harness R13's `bst_cdc`, `sdram_burst_engine`,
`sdram_axi_top_stream16`, bridge latch fix and controller `command.v` P1 fix.
The P1 fix is essential: two-word bursts previously could lose PM_STOP and
permanently stall SDRAM. The reader requests up to four 32-bit words, allows CPU
traffic between requests, handles arbitrary byte alignment/pitch, and consumes
only requested logical pixels. Odd row tails use a single RGB565 pixel packet.
The old prototype comments in retained transport files describe their original
campaign; their source is the physically exercised R13 build, not an older
unfixed prototype.

BUSY covers capture of a CDC request through the final physical LCD WR high
hold. Abort stops new reads and drains captured requests and accepted LCD
packets. A backend error permanently quarantines the reader and SDRAM
arbitration until a cold reset. The driver never releases the source lifetime
lock while DMA may still access it; an undrainable timeout panics. Software
abort never independently resets the CDC/controller.

The additional GPIO-page registers are:

| Offset | Register |
| --- | --- |
| 0x30 | Capability `0x4c444d31` (`LDM1`) |
| 0x40 | Command: 1 START, 2 ABORT |
| 0x44 | Status: bit 0 busy, bit 1 error, bit 2 fatal |
| 0x48 | Source byte offset within SDRAM |
| 0x4c | Source pitch in bytes |
| 0x50 | Width low 16, height high 16 |
| 0x54 | Native format (same UAPI values 1–4) |
| 0x58 | Successful DMA frame counter |
| 0x5c | Aligned SDRAM bytes read |
| 0x60 | Last submitted native source hash |
| 0x400–0x7fc | 256 RGB565 palette entries, one per 32-bit register |

Configuration/palette/CPU LCD packet writes are rejected while DMA is busy.
Legacy GPIO writes still work, including the independent I²C character display.
LCD1's existing registers and identification remain compatible.

`ZCORE_LCD_GETDMAINFO` returns support, active mode, completed frames, read
bytes and the source hash. The hash starts at 0x811c9dc5 and rotates left five
bits then XORs each native pixel (8 or 16 bits) in row order. `lcd-bench` dirties
the source before every submit, compares the hardware hash with the actual user
buffer, and checks physical LCD byte counts. This tests publication of fresh
pixels, not just command acceptance.

Use `echo N > /sys/module/lcd_zcore/parameters/dma` for a same-image MMIO
comparison and `echo Y > .../dma` to restore DMA. LCD DMA is the default on
capable hardware; older LCD1 hardware retains the MMIO path. VGA selection is
unchanged (`ZCORE_DISPLAY=vga`). Run `python3 scripts/test-lcd-dma.py` for the
formatter, GPIO/AXI, CDC reset matrix and actual SDRAM/controller contention
fixtures. Hardware timing closure and end-to-end measurements are recorded
separately below when completed.

Frame attribution after DMA is recorded in [the Pokémon profiling report](profiling/pokemon-dma/README.md), including the supplied 598-frame recording, renderer subphases and driver cache/transfer timings.
