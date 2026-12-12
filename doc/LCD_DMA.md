# LCD DMA

The LCD can read a game's draw buffer from SDRAM. Doom and Mage stay indexed. Pokémon stays BGR555. SDL stays RGB565. The FPGA looks up the palette and converts the pixels. There is no extra framebuffer and no CPU copy.

The program must not change the source until the call returns. The driver checks that the range is readable and that the address is in SDRAM, outside the upload and DTB area. The hardware checks the size, the pitch and the format when START is written. The palette is 512 bytes. It is reloaded when the file or the palette changes.

Before START, the driver runs `FENCE.I`. On this CPU that drains the write buffer and cleans the data cache, so the DMA sees the new pixels. A read-only DMA does not need a cache invalidate when it finishes.

The reader shares the SDRAM burst port with the CPU. It asks for up to four words, then lets the CPU use the bus. It handles an unaligned start and an unaligned pitch.

BUSY stays set until the last LCD write has finished. ABORT stops new reads and drains what was already accepted. A backend error stops the reader until a cold reset. The driver holds the source mapping until the DMA is done.

| Offset | Register |
| --- | --- |
| 0x30 | Capability `0x4c444d31` (`LDM1`) |
| 0x40 | Command. 1 is START, 2 is ABORT |
| 0x44 | Status. Bit 0 busy, bit 1 error, bit 2 fatal |
| 0x48 | Source byte offset in SDRAM |
| 0x4c | Pitch in bytes |
| 0x50 | Width in the low half, height in the high half |
| 0x54 | Pixel format, values 1 to 4 |
| 0x58 | Frames completed |
| 0x5c | Aligned bytes read |
| 0x60 | Hash of the last source |
| 0x400–0x7fc | 256 palette entries, one RGB565 value per word |

Writes to these registers are ignored while DMA is busy. The older GPIO LCD registers still work.

`ZCORE_LCD_GETDMAINFO` returns whether DMA is active, how many frames finished, how many bytes were read, and the source hash. The hash starts at `0x811c9dc5`. For each pixel it rotates left by five bits and XORs the pixel. `lcd-bench` dirties the buffer, then checks that hash and the number of LCD bytes.

```sh
echo N > /sys/module/lcd_zcore/parameters/dma
echo Y > /sys/module/lcd_zcore/parameters/dma
```

DMA is the default when the hardware supports it. `ZCORE_DISPLAY=vga` still selects VGA. `python3 scripts/test-lcd-dma.py` runs the RTL checks.
