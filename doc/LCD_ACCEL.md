# Hardware LCD writer

`z_core_lcd_stream.v` drives the same wires as [LCD.md](LCD.md). GPIO 9 and 10 stay on the character display. No rewiring is required.

The block is on when `ENABLE_LCD=1` in `axil_gpio`. The default parameter is 0, so a generic GPIO build is unchanged. This writer has no SDRAM master. The CPU sends pixels with MMIO stores. The DMA reader in [LCD_DMA.md](LCD_DMA.md) can feed the same queue.

One 32-bit store sends four RGB332 pixels. The FPGA expands them to eight LCD bytes. An RGB565 store sends two pixels. A fill sends the color and the count once, then runs on its own.

The queue holds 64 packets. A full queue stalls the write response. A write response means the packet was queued. BUSY clears only after the last WR pulse. The C code waits for that before it returns. A CPU `FENCE` does not drain this queue.

At 50 MHz the write low and write high times are 40 ns each, with 20 ns of data setup. A byte takes 100 ns. The ILI9341 minimum write cycle is 66 ns.

## Measured on the board

Bare-metal, October 31 2026. The picture matched the bars, the gradient, the moving square and the SDRAM framebuffer.

| Operation | GPIO | Hardware writer |
|---|---:|---:|
| First full clear | 282.374 ms | 18.164 ms |
| Generate and send an RGB332 frame (`r`) | 333.123 ms | 35.23–35.27 ms |
| Send a frame already in SDRAM (`v`) | — | 24.22–24.24 ms |
| 120 changing frames (`s`) | — | 33.355 ms each (29.98 fps) |

A prepared frame produced 153,611 WR edges. That is 153,600 pixel bytes plus 11 command bytes.

## Registers

Base address `0x04001000`. Stores must be aligned 32-bit writes. A bad write returns SLVERR. Change CTRL only while the writer is idle.

| Offset | Register | Meaning |
|---:|---|---|
| 0x10 | CTRL | Bit 0 owns the TFT pins. Bit 1 releases panel reset. Normal use writes 3. |
| 0x14 | STATUS | Bit 0 is busy. Bit 1 means the queue has space. Bits 15:8 are the queue count. |
| 0x18 | BYTE | Bit 8 is RS. Bits 7:0 are the byte. |
| 0x1c | RGB565_2 | Two pixels. The low halfword goes first. |
| 0x20 | RGB332_4 | Four pixels, lowest byte first. |
| 0x24 | FILL565 | Color in the low halfword. |
| 0x28 | FILL_COUNT | How many pixels to fill. 0 to 76800. Zero does nothing. |
| 0x2c | BYTES_SENT | WR edges since reset or disable. |
| 0x3c | ID | `0x4c434431` (`LCD1`). |

## Build

```sh
make lcd-test-fast
make test-lcd
make fpga
python3 scripts/upload.py /dev/ttyUSB0 build/lcd-accel/lcd_test.bin --reset
```

`make lcd-test` still builds the GPIO version. The fast binary checks the LCD1 ID and stops if the bitstream is older. Keys `b`, `r`, `v` and `s` match the table above.

```sh
python3 scripts/console.py --port /dev/ttyUSB0 --wait 10 --until LCD_STREAM_DONE s
```

The panel TE pin is not wired, so updates are not locked to the scan. RTL checks cover the pixel formats, the queue and the GPIO timing. Logs are under `build/lcd-accel/`.
