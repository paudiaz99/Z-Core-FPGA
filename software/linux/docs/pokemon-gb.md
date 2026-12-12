# Pokémon Yellow and Silver (static recompilation, touch LCD)

`pokeyellow` and `pokesilver` run Pokémon Yellow and Pokémon Silver in the
regular image. There is no Game Boy
emulator loop. At build time [gb-recompiled](https://github.com/sp00nznet/gb-recompiled)
translates the SM83 code of **your own ROM** into C, and the cross compiler
turns that C into RV32IMAC. A small runtime (`userspace/ports/gbrecomp/runtime`,
MIT, from gb-recompiled `ceb856b`) supplies memory, MBC, timer, PPU, a silent
APU and a fallback interpreter.

| | |
| --- | --- |
| Shell command | `pokeyellow` / `pokesilver` (also `Y` / `S` in the `games` menu) |
| Display | 160×144, 1:1, centred on the 320×240 touch LCD (BGR555 DMA) |
| Audio | none (APU registers are emulated silently, so game timing is kept) |
| Saves | `/root/POKEMON YELLOW.sav`, `/root/POKEMON_SLVAAXE.sav` (+ `.rtc`, the cartridge clock), written atomically every ~5 s after a change and on exit. `/root` is RAM, so copy them off before rebooting |
| ROMs | `/usr/share/games/gb/pokeyellow.gbc.gz`: Pokemon Yellow Version (USA, Europe), 1 MiB, header checksum `0x047C`. `/usr/share/games/gb/pokesilver.gbc.gz`: Pokemon - Silver Version (USA, Europe), 2 MiB, header checksum `0x0DAE`. Stored gzip-compressed and inflated into the game's heap at start (an uncompressed file also works with `--rom`). Each executable refuses any other ROM |
| Silver's clock | The MBC3 clock advances with emulated time while the game runs (so it runs slow when the game does) and catches up with wall-clock time when a saved `.rtc` is loaded |

## Controls

| Game Boy | Serial keys | Touch |
| --- | --- | --- |
| D-pad | arrows or WASD | pad in the left margin |
| A | Z or C | right circle `A` |
| B | X | left circle `B` |
| Start | Enter | `START` under the screen |
| Select | Tab, `\` or Backspace | `SELECT` under the screen |
| Quit | Ctrl-C | |

One serial character holds its button for 140 ms. Touch buttons are held for
as long as you press them.

## Options

```
pokeyellow --profile          # print game/present/idle ms and fps every 120 frames
pokeyellow --frameskip 1      # draw every second frame (game logic still runs every frame)
pokeyellow --fps 0            # no 60 Hz pacing (benchmark)
pokeyellow --headless --frames 600 --profile   # CPU only, no LCD
pokeyellow --trace-entries /root/yellow.trace  # log code reached by the interpreter
pokeyellow --rom FILE         # alternative path to the same ROM (or GB_ROM=FILE)
pokeyellow --headless --check-present --frames 3000   # test the LCD row bands against the framebuffer
```

## Why they fit the main image

The full recompilation (every reachable byte) produces 54 MB of C, and its
RV32 text needs a 16 MiB contiguous block. That is impossible next to the other
games on a 64 MiB no-MMU board. The packaged build instead:

1. recompiles only code that was actually reached (`--no-scan --use-trace`,
   with the trace in `package/zcore-pokeyellow/pokeyellow.trace`, 5,664 entry
   points collected from scripted and random play). It also makes in-function
   jump targets dispatchable (`--dispatch-blocks`, patch in
   `package/zcore-gbrecomp/`), so code not in the trace drops into the
   interpreter for at most a block or two before returning to compiled code;
2. compiles the generated code with `-Os` (3.6 MB text);
3. loads the 1 MiB ROM from a gzip file (513 KB) into its own heap block instead
   of linking it.

The resulting footprint (text+data+bss+64 KiB stack) is 4,082,064 bytes for
Yellow, which is one **4 MiB** buddy block, the same class as Cave Story. Its
ROM adds a 1 MiB allocation at run time.

Silver is built the same way (`package/zcore-pokesilver/pokesilver.trace`,
15,577 entry points). Its footprint is 2,898,528 bytes (2.5 MB text), also a
4 MiB block, and its ROM adds 2 MiB at run time. `scripts/verify-build.py` and
the build script fail if either game grows past 4 MiB.

Both games add about 8.2 MB of files to the RAM-held initramfs (37.6 MB in
total). The initramfs must unpack while its compressed copy is still in the
reserved kernel image: with uncompressed ROMs (39.4 MB) the boot ran out of
memory, which is why the ROMs are stored compressed. Silver was
tried in the Pokémon Emerald image first, but there it took the last free
16 MiB block that `pokeemerald` needs ("Unable to allocate RAM for process
text/data"), so it lives in the regular image instead.

## Performance work in the runtime

These changes are in `userspace/ports/gbrecomp/runtime`. Host timings are for a
24,000-frame scripted run:

| Change | Host time |
| --- | --- |
| upstream runtime | 13.1 s |
| tile-at-a-time PPU writing BGR555 directly (bit-identical frames) | 7.6 s |
| `--dispatch-blocks` (interpreter calls 18 M → 60 k) | 6.9 s |
| HALT fast-forward to the next PPU/timer event; silent APU | 3.4 s |
| inline PPU sync fast path; APU catch-up only when registers are touched | 2.9 s |
| per-scanline cache: a line is redrawn only if VRAM/OAM/palettes/display registers changed | 1.8 s |
| `gb_tick` fast path for the common state (only MBC3+TIMER carts tick an RTC) | 1.64 s |

Frame checksums were compared after every runtime change, using the same
recompiled code before and after. All runs produced identical frames.

### On the board

The CPU runs at 50 MHz. Its I-cache is 16 KiB and direct-mapped, the D-cache
is 32 KiB and 2-way, and both use one-word (4-byte) lines. `perf stat` on a
headless run shows an IPC of about 0.29. Roughly half of all cycles are spent
on I-cache misses (the generated code is 3.6 MB) and a fifth on D-cache misses.
That shaped the board-specific choices:

* The hot runtime functions are marked `hot`, so GCC places them together
  in `.text.hot`. Do not link with `--sort-section=name`: that bFLT jumped into
  the boot ROM on every run.
* The LCD gets only the band of rows whose pixels changed. The PPU hashes each
  redrawn row while it is still in cache. Comparing against a shadow copy cost
  more (23 ms per frame) than sending the rows.
* `PRESENT` is synchronous at about 1.8 Mpixel/s: a full 160×144 frame costs
  ~13 ms, and an unchanged frame costs nothing.

Measured on the LCD with `--profile` (60 = full Game Boy speed):

| Scene | Yellow | Silver |
| --- | --- | --- |
| static screens (copyright, still title) | 60 | — |
| intro animation | 18–24 | 6–7 |
| Pikachu's cry (busy loop) | 6–7 | — |
| Oak's speech, text, menus | 11–20 | 11–17 |

The game logic slows down with the frame rate; no time is skipped. The board is
about 1000× slower than the build PC per frame. `--frameskip 1` saves rendering
and LCD time on busy screens.

Board runs reproduce the PC's frame checksums exactly in headless mode (Yellow
1,800 frames, Silver 3,000 frames). On the LCD, a stray touch-panel reading
changed the input once in four runs. Silver shows a slight distortion at the
bottom of the LCD that the PC's frames do not have; `--check-present` (headless)
confirms the rows sent to the LCD match the framebuffer, so it is on the
LCD/driver side and not investigated further.

## Rebuilding / refreshing the trace

```sh
make -C sources/buildroot-2025.02.1 O=$BR_OUT zcore-pokeyellow-rebuild   # or zcore-pokesilver-rebuild
```

To extend coverage, play with `--trace-entries /root/yellow.trace` and copy the
file back. Merge it into `package/zcore-pokeyellow/pokeyellow.trace` (or the
Silver trace) with `sort -u`, then rebuild. Check the footprint line in the build output, because
more code means more text.

ROM-derived files (generated C, the executable, the installed ROM) stay on this
machine. The package is marked `REDISTRIBUTE = NO`.
