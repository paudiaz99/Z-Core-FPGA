# LCD video on Linux

For shared-pin touch using the DE10-Lite onboard ADC, Linux input, and SDL,
see [the touchscreen guide](touchscreen.md). The [original plan](touchscreen-plan.md)
also records the independent-controller alternative.

See [the sibling repository audit](repositories.md) for fetched branches and
preserved local changes.

The preferred display is the existing ILI9341 320×240 LCD, using the packed
LCD1 queue and native-buffer DMA accelerator in `../Z-Core-FPGA`. VGA remains built and selectable.

The wiring is unchanged: JP1 1–8 = D0–D7, 13 = RST, 16 = CS, 17 = RS,
18 = WR, 19 = RD. GPIO 9/10, used by the separate character display, are
preserved. The LCD engine owns the TFT pins while enabled, including against
legacy GPIO DATA/DIR writes by the status monitor.

## Driver and presentation contract

`drivers/lcd-zcore.c` binds `zcore,lcd-stream` at 0x04001010 and checks the
LCD1 ID at 0x0400103c. An older FPGA without that ID does not expose the LCD
device, allowing automatic VGA fallback. Initialization uses the same tested
landscape orientation (MADCTL 0xe8), reset sequence and RGB565 panel mode as
the sibling hardware project.

`/dev/zcore-lcd` is a root-only synchronous presentation device. Its fixed-width
ABI is in `userspace/include/zcore_lcd.h`:

- `GETINFO`: engine ID, panel dimensions and supported format bits.
- `PRESENT`: caller pointer, destination rectangle, source byte pitch and format.
- `PALETTE`: 256 RGB565 entries, private to the open file.
- `FILL`: hardware solid-color fill of a rectangle.
- `GETSTATS`: physical WR byte count and BUSY, sampled under the stream mutex.
- `GETDMAINFO`: capability, mode, completed frames/read bytes and native source hash.

On DMA-capable hardware, the driver publishes the caller's native buffer and
starts a read-only SDRAM burst transfer. Hardware performs RGB332 expansion,
BGR555 conversion and indexed palette lookup into RGB565. There is no frame
staging copy or CPU pixel-packing pass. The source must remain unchanged until
PRESENT returns; the driver retains its NOMMU mapping through the final physical
LCD write. Only command metadata and the 512-byte palette are copied.

Older LCD1 hardware and the optional comparison mode retain direct packed MMIO.
The existing GPIO/I²C pin ownership is preserved. See [the DMA contract and
registers](lcd-dma.md) for cache publication, abort/completion and diagnostics.

## Application paths

- SDL software window surfaces use native RGB565 on LCD. Dirty rectangles
  reference the existing surface directly; there is no RGB332 conversion array.
  The 320×200 window is centered vertically on the 320×240 panel.
- Doom passes its existing 320×200 indexed screen and a gamma-corrected RGB565
  palette. DMA hardware performs palette lookup and conversion; the old
  full-frame indexed-to-RGB332 staging loop is bypassed.
- Pokémon passes its existing 240×160 BGR555 draw buffer. Conversion to RGB565
  happens in hardware, centered at (40,40). It does not construct or send the
  old 320×200 bordered RGB332 staging frame.
- Mage Embler passes its native 320×240 indexed engine buffer and palette
  directly, bypassing its scaled SDL conversion surface.
- Borders are cleared by the hardware fill engine when a presentation file is
  opened. VGA implementations remain available, including their previous
  packed paths.

`ZCORE_DISPLAY=auto` (also the unset default) prefers LCD and falls back to
VGA. `ZCORE_DISPLAY=lcd` requires LCD. `ZCORE_DISPLAY=vga` forces VGA.
`SDL_ZCORE_VGA=/path` still selects the explicit VGA sink for SDL and Pokémon
and preserves host capture tests.

The compact Pokémon profile also includes standalone Doom shareware so one
Linux boot can exercise both games. Example commands at the board shell:

```sh
lcd-bench
ZCORE_DISPLAY=lcd doom -iwad /usr/share/doom/doom1.wad -warp 1 1 --frames 120
ZCORE_DISPLAY=lcd POKE_PROFILE=1 pokeemerald --frames 120 --press 0:start
ZCORE_DISPLAY=vga doom -iwad /usr/share/doom/doom1.wad --frames 2
```

Check `doom -help`/the platform entry point for supported bounded-run arguments;
the board port accepts `--frames`. `lcd-bench` reports fill and ten prepared transfers for each native format,
including physical completion and cache publication, excluding generation.
Board validation separately checks exactly 153,611 physical bytes per
full-panel update and BUSY=0 on completion. Those are transfer timings, not game frame rates.

## Native-buffer DMA

Read-only SDRAM DMA is implemented and selected by default when the LDM1
capability is present. Doom and Mage submit their indexed render buffers;
Pokémon submits BGR555; SDL submits RGB565. There is no source-pool copy or
conversion buffer. The old Harness VGA descriptor API is not used: its burst
transport and controller fixes are reused with a new LCD sink.

See [lcd-dma.md](lcd-dma.md) for implementation, same-image MMIO comparison and
current DMA validation. The measurements below describe the earlier MMIO
baseline and remain useful for comparison.

## Validation

`make test` runs the actual driver's stream loops against a host MMIO model:
all four formats, 5,120 width/stride/alignment cases, every BGR555 input,
bounds, source faults and a full-panel fill. `make test-sdl2` checks native
RGB565 surface pointers, dirty rectangles and errors with a mocked LCD device,
plus the existing real SDL VGA and terminal tests. The copied GPIO and LCD RTL
are byte-identical to the sibling project; its `make test-lcd` checks emitted
bytes, FIFO/backpressure, timing, completion, reset and character-display pins.
CPU/cache/compressed regressions remain in `make test-rtl`.

Build and board evidence is kept under
`$BUILD_OUT/lcd-linux-logs/`.
Hardware measurements and the final bitstream/image hashes are recorded there
separately from the sibling bare-metal baseline. FPGA timing closure remains a
separate requirement from successful functional bench tests.

## Earlier MMIO connected-board results, 2026-10-31

The compact image booted with Image SHA-256
`ac622a499ea2fb3e5b6596b56d54b721f062e0500d2bd983c8eade82046b9a0d`
and the matching Linux/LCD SOF
`4bc3c10fa4cc6a8ded47515292df6ddc78e19cd276010d4d5f184d6a2224b6ab`.
Linux bound LCD1 and exposed both `/dev/zcore-lcd` and `/dev/zcore-vga`.

| Linux measurement | Result |
| --- | --- |
| Full 320×240 hardware fill, physical completion | 15.986 / 16.586 ms |
| Prepared RGB332 320×240, ten transfers per sample | 23.704 / 23.752 ms per frame |
| Doom | 60 gameplay frames on LCD; exit 0; webcam confirmed |
| Pokémon | 180 intro/title frames on LCD; exit 0; webcam confirmed |
| Pokémon steady samples after 30 warmup frames | 150 samples, 253.22 ms/frame average |
| Pokémon DrawFrame / LCD blit / checksum | 189.33 / 36.09 / 22.45 ms average |

The game samples are an intro/title workload, not an overworld FPS benchmark.
They identify rendering as the largest cost; DMA transfer gains alone must not
be represented as an equivalent whole-game speedup.

The compact boot bundle's benchmark reports timings. Physical counts were
read separately through `/dev/mem`: its two fills (including open-time clear)
and ten frames produced exactly **1,843,332** WR bytes. After two benchmark
runs, 60 Doom frames and 180 Pokémon frames, the counter was exactly
**25,654,146**, matching every window command, clear and pixel byte. STATUS=2
means FIFO space available and BUSY clear. No counter reset occurred between
these checks. The source benchmark also includes an ioctl counter-check path
for subsequent builds.

Raw logs, photos, `pokemon-profile.json` and `build-evidence.json` are under
`$BUILD_OUT/lcd-linux-logs/`. The regular image
retains all ports and gets CPU/SDL simulation checks; the compact Doom/Pokémon
bundle is the one booted and photographed on the board.

The matching fit used 35,674 logic elements. Quartus completed with zero errors
and 254 warnings; worst setup slack was **−19.988 ns**, so timing is not closed.
Functional success on this connected board does not establish a reliable
50 MHz implementation across conditions.
