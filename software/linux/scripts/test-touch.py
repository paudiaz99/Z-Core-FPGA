#!/usr/bin/env python3
"""Shared-pin touch tests; no board or analog simulation claims."""
from pathlib import Path
import os
import subprocess
ROOT = Path(__file__).resolve().parents[1]
from fpga_root import fpga_root
RTL = fpga_root(ROOT) / 'rtl'
OUT = ROOT / 'build/touch-tests'
OUT.mkdir(parents=True, exist_ok=True)
subprocess.run(['iverilog', '-g2012', '-DZCORE_TOUCH_TEST', '-s', 'lcd_dma_gpio_tb',
                '-o', str(OUT/'gpio.vvp'), str(ROOT/'hardware/tests/lcd-dma-gpio.sv'),
                *[str(RTL/f) for f in ('axil_gpio.v','z_core_touch.v','z_core_lcd_stream.v','z_core_lcd_dma.v')]],check=True)
subprocess.run(['vvp',str(OUT/'gpio.vvp')],check=True,timeout=30)
subprocess.run(['iverilog','-g2012','-s','touch_sampler_tb','-o',str(OUT/'sampler.vvp'),
                str(ROOT/'hardware/tests/touch-sampler.sv'),str(RTL/'z_core_touch.v')],check=True)
subprocess.run(['vvp',str(OUT/'sampler.vvp')],check=True,timeout=10)
subprocess.run(['gcc','-std=c99','-O2','-Wall','-Wextra','-Werror',
                '-I'+str(ROOT/'userspace/include'),str(ROOT/'tests/touch_input.c'),
                '-lm','-o',str(OUT/'input')],check=True)
subprocess.run([str(OUT/'input')],check=True,timeout=10)
