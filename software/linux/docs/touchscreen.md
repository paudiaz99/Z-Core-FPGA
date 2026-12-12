# Touch input using the DE10-Lite onboard ADC

The selected implementation retains the WPSH412 LCD wires, shares its four
touch electrodes under FPGA control, and reads **MAX 10 ADC1 channels 2/3**
(Arduino A1/A2). A0 is not used: it is broken on this board.
It does not use the independent TSC2046 or JP1 21–25 proposed in the original
[alternatives document](touchscreen-plan.md).

This is an opt-in hardware candidate. Digital simulations and software builds
do not establish that the physical screen's touch sensing works. The default
FPGA build excludes the sampler and the default DT node is disabled. Do not
enable sampling until the analog wiring and shield electrode paths have been
checked. The 2026-11-07 bench session programmed a separate touch-enabled
candidate; its calibration is still in progress (see below).

## Connections

Keep these existing LCD wires:

| Screen label | Touch function | Existing FPGA connector |
| --- | --- | --- |
| LCD_D0 | X+ | JP1 pin 1 |
| LCD_RS | X− | JP1 pin 17 |
| LCD_CS | Y+ | JP1 pin 16 |
| LCD_D1 | Y− | JP1 pin 2 |

All other LCD, UART, character-display, and reset wires stay in their documented
positions. The additional analog connections use **JP8**, the board's separate
six-pin Arduino analog header, not unused JP1 digital pins:

| Analog signal path | DE10-Lite destination | ADC channel |
| --- | --- | --- |
| Screen LCD_CS / Y+ → buffer A input; buffer A output → board | JP8 pin 2, A1 / ADC_IN1 | ADC1 channel 2, internal F4 |
| Screen LCD_RS / X− → buffer B input; buffer B output → board | JP8 pin 3, A2 / ADC_IN2 | ADC1 channel 3 |
| Buffer 3.3 V supply | JP1 pin 29 | Supply only |
| Buffer ground | JP1 pin 30 (same ground as screen) | Ground |

Use the JP8 pin-1 mark and the A1/A2 labels; leave A0 (JP8 pin 1) unconnected. The shield's Arduino header positions
are unrelated to this project's existing JP1 wiring. These are **additional
taps**, not replacements for LCD_CS→JP1 16 and LCD_RS→JP1 17.

### Why buffers are part of the design

The [Terasic board schematic, sheet 13](https://faculty-web.msoe.edu/johnsontimoj/Common/FILES/de10-lite.pdf)
shows 316 Ω + 316 Ω dividers before each analog buffer. Thus the analog header
loads a source with about **632 Ω**. A direct tap can substantially load a
resistive panel and distort coordinates. A normal high-impedance ADC-input
assumption does not apply to JP8.

Place two high-impedance voltage followers between the screen taps and JP8.
For each follower: panel tap → non-inverting input; amplifier output → its
inverting input and the assigned JP8 input. Select a unity-gain-stable,
rail-to-rail input/output amplifier suitable for a 3.3 V supply and at least
6 mA source drive into the board divider. Provide local supply decoupling and
verify loaded output swing, stability, and settling. This specifies the circuit
requirements; no particular untested breakout is assumed to meet them.

### Available part: MCP6284

The user has an **MCP6284**, so this is the preferred buffer prototype. Its
[Microchip datasheet, Table 3-2 and sections 4.6–4.7](https://ww1.microchip.com/downloads/aemDocuments/documents/APID/ProductDocuments/DataSheets/20001811F.pdf)
specifies a 2.2–6.0 V supply, rail-to-rail inputs/outputs, and configurations for
the unused amplifiers. The quad has four channels; use A and B for sensing.
All pin numbers below apply to the **14-pin MCP6284 PDIP/SOIC/TSSOP**, viewed
using its pin-1 mark. These are not the MCP6022 supply connections.

| MCP6284 connection | Connect to |
| --- | --- |
| Pin 4, VDD | JP1 pin 29, 3.3 V |
| Pin 11, VSS | JP1 pin 30, ground |
| Pin 3, A non-inverting input | Additional tap from screen LCD_CS; retain LCD_CS→JP1 16 |
| Pins 1 and 2 joined, A output/feedback | JP8 pin 2, A1 / ADC_IN1 |
| Pin 5, B non-inverting input | Additional tap from screen LCD_RS; retain LCD_RS→JP1 17 |
| Pins 7 and 6 joined, B output/feedback | JP8 pin 3, A2 / ADC_IN2 |

Put a **100 nF ceramic capacitor** close between pins 4 and 11. Provide a
nearby **1 µF or larger supply capacitor** as specified in the datasheet; this
may be shared with nearby analog circuitry. Keep signal/feedback wires short
and verify loaded output swing/settling on the actual board. The component is
a suitable prototype choice, not a claim of measured screen accuracy.

Do not leave the unused C/D amplifier inputs floating. With no extra resistors,
use the manufacturer's Figure 4-6B configuration: connect **pins 10 and 12 to
3.3 V**, **pins 9 and 13 to ground**, and leave **outputs 8 and 14 unconnected**.
This holds the unused stages in a defined state; the midpoint-reference follower
configuration in Figure 4-6A is another option if suitable resistors are available.
Do not connect outputs 8/14 to a supply rail.

### Alternative part: MCP6022

A different prototype candidate is **MCP6022-E/P**, the dual amplifier in an
8-pin DIP package. Its [Microchip datasheet](https://ww1.microchip.com/downloads/en/DeviceDoc/20001685E.pdf)
specifies unity-gain stability, rail-to-rail input/output, and 2.5–5.5 V operation.
For that package, connect pin 8 to 3.3 V and pin 4 to ground, with a 100 nF
ceramic capacitor close between them. Connect LCD_CS to pin 3, join pins 1/2,
and connect pin 1 to JP8 A1. Connect LCD_RS to pin 5, join pins 6/7, and connect
pin 7 to JP8 A2. Identify pin 1 from the notch/dot. Keep connections short;
verify loaded swing and settling before enabling. This is a prototype circuit,
not a measured guarantee of calibration accuracy on this shield.

The onboard ADC is still the converter; the added circuitry only avoids loading
the panel. Reworking the board dividers to higher impedance is another hardware
option, but it is not required or implemented here. Do not cut screen traces or
connect a second electrode-driving touch controller in parallel.

The [DE10-Lite manual, section 3.7](https://e2e.ti.com/cfs-file/__key/communityserver-discussions-components-files/73/DE10_2D00_Lite_5F00_User_5F00_Manual.pdf)
documents the 5 V header range and 2.5 V ADC range. A 3.3 V panel signal should
produce roughly 1.65 V at the ADC and a code near **2703**, not 4095. Measure the
actual high code after buffering; use it in `zcore,rail-code`.

Before enabling, verify the manufacturer electrode mapping on the actual shield,
that released header pins genuinely reach the resistive electrodes without a
competing driver, and the plate resistance/FPGA drive-current requirements.
The shield's buffer routing and the actual panel resistance have not been
measured here. These checks determine whether this shared-pin circuit is
electrically usable on that shield revision. Existing weak CS pull-ups also load
the measurement; evaluate them during calibration.

## How sampling works

`../Z-Core-FPGA/rtl/z_core_touch.v` implements a one-shot scan:

1. Block new LCD register writes, retaining DMA ABORT access and unrelated GPIO.
2. Wait until accepted DMA traffic and the LCD queue physically finish. Never
   steal pins from a DMA that has not drained.
3. Hold WR/RD inactive and take over just D0, D1, CS, and RS. Release electrodes
   briefly between drive configurations; allow 100 µs settling per conversion.
4. Drive X+=0/Y−=1 and read X−/Y+ for contact detection; drive the X axis and
   read Y+ for X; drive the Y axis and read X− for Y.
5. Restore LCD ownership before admitting new writes; publish all four ADC
   values and the completion sequence together.

The Intel Modular ADC control core uses the board's 10 MHz ADC clock through
its own PLL, external reference, and 50 MHz command/response interface. Its
fixed analog pins are owned internally by the ADC IP, not ordinary GPIO ports.
Vendor licensing and regeneration are recorded in the FPGA repository.

An ADC handshake/response timeout releases the touch override and latches a
fault until reset. Late responses cannot start another scan. A hung pre-existing
DMA is not forcibly released; its existing abort/reset/lifetime rules apply.

### Register contract

The registers occupy unused offsets 0x800–0x81f of the GPIO page, outside the
LCD driver's 0x10–0x7ff mapping. Base physical address: **0x04001800**.

| Offset | Register |
| --- | --- |
| 0x00 | Read-only `TSC1` capability, 0x54534331; absent in the default bitstream |
| 0x04 | Write 1 to start one scan; requires LCD control=3 and no busy/fault |
| 0x08 | Status: bit 0 busy, bit 1 sticky ADC fault |
| 0x0c | Last complete sample: X bits 11:0, Y bits 27:16 |
| 0x10 | Last complete sample: Z1 bits 11:0, Z2 bits 27:16 |
| 0x14 | Successful scan sequence counter; failed scans do not increment |

Only the kernel input driver should start scans. Whole-register writes through
the legacy GPIO mapping cannot override the hardware's electrode ownership.

## Linux and applications

`drivers/touch-zcore.c` reports standard evdev `ABS_X`, `ABS_Y`, `ABS_PRESSURE`,
`BTN_TOUCH`, and `SYN_REPORT`. Polling runs only while an input consumer is open,
with a 20 ms minimum interval **after** the previous poll completes. This is an
up-to-50-Hz design, not a guaranteed 50 Hz under LCD load. There is no new IRQ
controller, continuously running CPU sampler, framebuffer copy, or touch DMA.

The driver starts a scan and returns immediately, then checks completion once
at the next poll. It does not repeatedly wake waiting for DMA or the ADC. A
completed result normally reaches evdev at the next 20 ms poll; DMA draining
can defer it to a later poll. It releases contact and stops acquisition on a
fault. The DT properties `zcore,rail-code` and
`zcore,contact-threshold` configure contact detection. Generic touchscreen
min/size/swap/inversion properties configure the measured raw axes. Defaults
are provisional electrical values, not calibration evidence.

The custom SDL backend now discovers a single-touch evdev device without udev.
`SDL_ZCORE_TOUCH=/dev/input/eventN` selects one explicitly; `SDL_ZCORE_TOUCH=none`
disables it for comparison. Device numbering is not assumed to be `event0`.
It handles complete reports, dropped-report resynchronization, disconnection,
and release. The application uses normal `SDL_FINGERDOWN`, `SDL_FINGERMOTION`,
and `SDL_FINGERUP` events through `SDL_PollEvent`.

Kernel calibration maps the sensor to physical landscape axes. SDL then maps
the panel to its current 320×200 window at panel offset (0,20). A border-started
contact is ignored through release; an active drag outside the window clamps
and still releases. The panel has one contact. Keyboard-only game logic still
needs a touch action mapping, and the direct native Pokémon port does not gain
an SDL input loop automatically.

Development programs included in the regular application package:

```sh
cat /proc/bus/input/devices
touch-events /dev/input/eventN 30
ZCORE_DISPLAY=lcd touch-demo
ZCORE_DISPLAY=lcd touch-demo --paint
```

`touch-events` prints raw input coordinates for corner/center inspection.
With an input consumer open, the read-only diagnostic
`/sys/bus/platform/devices/*touch*/raw_sample` also exposes the last complete
X/Y/Z1/Z2 sample, sequence, and status, including untouched samples. Reading it
does not start a scan. Use it to establish rail/contact thresholds independently
of whether evdev currently considers the panel pressed.
`touch-demo` uses finger events for a tap-the-target game and a paint view.
Press Q/Escape to exit, R to clear paint. Configure the measured axis bounds and
rotation in the DT, then check the paint pointer against the screen. A full
affine calibration wizard is not included; bounds and orientation must be
measured on the actual assembly.

## Build and bring-up

The regular Buildroot application package builds the diagnostics and game.
`scripts/prepare-kernel.py` installs the driver and binding. Input/evdev options
are in `configs/linux.config`. `board/zcore/zcore.dts` keeps touch disabled.

Build a separate touch FPGA candidate:

```sh
python3 scripts/build-fpga.py --touch-adc --action build \
  --quartus-bin $HOME/quartus/bin \
  --output $BUILD_OUT/fpga-touch-candidate
```

Stage a matching candidate with touch **disabled**, without replacing release
images or programming the board:

```sh
python3 scripts/stage-images.py \
  --output $BUILD_OUT/buildroot \
  --fpga $BUILD_OUT/fpga-touch-candidate \
  --images $BUILD_OUT/touch-images
```

After wiring/electrical checks, adding `--touch-adc` to that staging command
enables the touch node in the **candidate DTB**. The flag requires a touch-enabled
SOF. Inspect the candidate timing report and manifest before deploying; a
successful fit with negative timing slack is not a reliable release. Use the
existing reboot/upload workflow only when that hardware candidate is ready.

### Validation evidence and limits

The 2026-11-07 candidate completed Quartus compilation with zero errors and
218 warnings. It uses **39,833 / 49,760 logic elements**, one ADC block, and
two PLLs. That build's pin report confirmed ADC1IN1=F5, ADC1IN2=F4 and ADC clock=N5.
Since 2026-11-29 the sampler uses ADC1 channels 2 and 3 (A1/A2) instead of 1 and 2
(`scripts/generate-touch-adc.sh`, `z_core_touch.v`), because A0 is broken.
These are whole-design resources, not a measured incremental touch cost.

**Timing is not closed:** worst setup slack is **−20.006 ns** on the 50 MHz CPU
clock domain. The bitstream is a development candidate, not a timing-qualified
release. The existing project already documents negative timing slack; this
build does not resolve that broader issue.

The matched candidate is staged at
`$BUILD_OUT/touch-images/`, with touch disabled
in its DTB. Its manifest includes exact Image/DTB/SOF hashes, source hashes,
resource/timing results, and unverified physical/performance flags. Canonical
release bundles were not replaced. The separate `touch-enabled-images/` bundle
was subsequently programmed for the bench session below.

Validation passed: shared-pin sampler/AXI fixtures; 43 host unit tests; SDL
LCD/VGA and injected single-touch events; native-format LCD DMA and actual
SDRAM-controller fixtures; all existing CPU/cache RTL suites; RV32 kernel,
SDL, application, and initramfs builds. Diagnostics and the touch game are in
the candidate rootfs. The binding YAML was parsed and the DTB compiled; a full
dt-schema validation was not run.

The development evidence directory is `build/touch-research/`. Run:

```sh
make test-touch
make test-sdl2
make test-lcd-dma
make kernel-check
python3 scripts/test-rtl.py all \
  --cross $BUILD_OUT/buildroot/host/bin/riscv32-buildroot-linux-uclibc-
```

Digital fixtures check pin ownership during DMA, ADC channels and backpressure,
coherent publication, blocked LCD writes, fault quarantine, restored display
output, SDL viewport mapping, dropped reports, and disconnect releases. Existing
LCD/native-format/SDRAM and CPU/cache tests remain relevant. These fixtures model
ADC replies; they do not simulate the analog panel, validate amplifier loading,
or prove physical coordinate accuracy.

Measure before claiming a negligible game cost. Four 100 µs settling periods
plus conversion/restore time pause the LCD per scan; at an ideal 50 scans/s,
settling alone consumes about **2% of LCD bus time**. Actual rates depend on
DMA draining and scheduling. With no open input consumer there are no scans.
Compare disabled, open-but-idle, and continuous-touch workloads using the same
image/SOF, collecting CPU time, median/p95 frame times, scan rate, and latency.
No game-performance measurements or no-performance-penalty claim have been made.

### Physical bring-up, 2026-11-07

The user measured **3.2 V between MCP6284 pins 4 and 11**. The separate
touch-enabled candidate programmed successfully, booted Linux, and registered
`Z-Core resistive touchscreen` as `/dev/input/event0`. Repeated ADC snapshots
advanced without a fault. For example, an untouched sample was
`x=2748 y=285 z1=144 z2=2757`; a contact sample was
`x=1527 y=1132 z1=327 z2=2297`. These are observations from this assembly,
not general calibration constants.

The evdev diagnostic captured press, movement, and release. The user confirmed
that SDL paint draws, but physical left moves the drawing up and physical down
moves it right. This indicates swapped axes with the current landscape LCD
orientation. `touchscreen-swapped-x-y` corrects this in the DT for all input
consumers; the originally booted DTB does not contain that correction. Corner
limits and center accuracy still need measurement and a corrected DTB reboot.

Exact boot, raw-sample, and evdev logs are under
`logs/reboot/touch-bringup-20261107/`; the evolving session record is
`build/touch-research/bringup-20261107.json`. ADC/contact and paint functionality
are established, but calibration, physical timing closure, and performance
remain unverified.
