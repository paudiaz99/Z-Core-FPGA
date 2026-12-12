The native-buffer LCD DMA implementation is built for both Linux images. Board
programming and physical testing were deferred at the user's request. The
currently running FPGA was not changed by this DMA task.

The Quartus build was still routing when the user requested immediate commands.
After it finishes successfully, run `make images poke-images` to stage the new
DMA bundles; until that command, the active bundles are the older MMIO builds.
CPU simulations continue in the background; check their logs before claiming
full boot validation.

From `software/linux`, upload the compact image
(which contains both Doom and Pokémon):

```sh
make images poke-images
python3 scripts/reboot.py --images build/poke-images --reprogram --capture 120
python3 scripts/console.py --interactive
```

The first command programs the matching volatile SOF, uploads at 115200 baud,
and waits for boot. Allow about 17 minutes for upload, plus Linux boot. Keep
115200; the previous 460800 mode was unreliable. Log in as `root` (no password).
The console escapes with Ctrl-]; Ctrl-C is sent to the running application.

At the Linux shell, compare MMIO and DMA using the same image and bitstream:

```sh
echo 0 > /proc/sys/vm/nr_trim_pages
ls /dev/zcore-lcd /dev/zcore-vga
cat /sys/module/lcd_zcore/parameters/dma

echo N > /sys/module/lcd_zcore/parameters/dma
lcd-bench
echo Y > /sys/module/lcd_zcore/parameters/dma
lcd-bench
```

Expect `LCD_BENCH_OK` for each run. The DMA run must report `transport=DMA`,
source hash verification for all four formats, successful unaligned/pitched
checks, and rejection of peripheral/kernel source addresses. Timings include
cache publication and final physical LCD strobes, excluding buffer generation.
DMA remains enabled after the commands above.

Run bounded game tests:

```sh
ZCORE_DISPLAY=lcd doom -warp 1 1 --frames 60
echo DOOM_EXIT=$?
ZCORE_DISPLAY=lcd POKE_PROFILE=1 pokeemerald --frames 180 --press 0:start --press 40:start --press 80:start --press 120:a
echo POKE_EXIT=$?
```

Both should return zero. Pokémon prints frame, rendering, blit and checksum
profile data. This intro/title workload is not an overworld FPS measurement.
Use the webcam to confirm display output; successful source hashes and LCD byte
counts alone do not prove the panel displays correctly.

For interactive use:

```sh
ZCORE_DISPLAY=lcd doom -warp 1 1
ZCORE_DISPLAY=lcd pokeemerald
```

Run one game at a time; Ctrl-C exits. Pokémon: Enter = Start, Z/C = action,
X = cancel, arrows = movement. To leave Pokémon running, launch the second
command and escape the host console with Ctrl-]. The UART is then available
for a later console session.

On the host, capture a webcam frame if needed:

```sh
timeout 20 ffmpeg -hide_banner -loglevel error -f v4l2 -input_format mjpeg -video_size 1920x1080 -i /dev/video0 -frames:v 1 -y /tmp/lcd-dma-test.png
```

The regular image uses the same bitstream and includes all previous game ports:
`python3 scripts/reboot.py --images build/images --reprogram --capture 120`.
VGA remains selectable with `ZCORE_DISPLAY=vga`.

Implementation and invariants: [LCD DMA](lcd-dma.md). Build/test/review evidence:
`$BUILD_OUT/lcd-dma-logs/`. The two active bundles
include matching Image/DTB/SOF plus manifest and SHA256SUMS. Previous active
bundles are retained in `lcd-dma-backup/previous-images` and
`lcd-dma-backup/previous-poke-images` on the same build store.

After usage resets, inspect the final Quartus timing/resource report and the
CPU-simulation logs, collect the same-image MMIO/DMA benchmark results and
webcam/game evidence, then consider improvements. Do not infer whole-game FPS
speedup from transfer timings. The existing renderer remains a separate cost.
