#!/usr/bin/env python3
"""Check the real LCD C implementation and replay its writes through GPIO RTL."""
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
out = ROOT / "build/lcd"
out.mkdir(parents=True, exist_ok=True)

def run(command):
    subprocess.run(list(map(str, command)), cwd=ROOT, check=True, timeout=180)

run(["make", "lcd-test"])
run(["cc", "-std=c11", "-O2", "-Wall", "-Wextra", "-Werror",
     "-Isoftware/libs", "-include", "tests/lcd/mock_mmio.h",
     "software/libs/lcd.c", "software/libs/lcd_gpio.c", "tests/lcd/stream_test.c",
     "-o", out / "stream-test"])
trace = out / "gpio-trace.txt"
run([out / "stream-test", trace])
run(["iverilog", "-g2012", "-s", "gpio_replay", "-o", out / "gpio-replay.vvp",
     "rtl/axil_gpio.v", "tests/lcd/gpio_replay.sv"])
run(["vvp", out / "gpio-replay.vvp", f"+trace={trace}"])

run(["make", "-C", "software/lcd_test", "ACCEL=1", "OUT=../../build/lcd-accel"])
run(["iverilog", "-g2012", "-s", "accel_tb", "-o", out / "accel.vvp",
     "rtl/axil_gpio.v", "rtl/z_core_lcd_stream.v", "tests/lcd/accel_tb.sv"])
run(["vvp", out / "accel.vvp"])
