#!/usr/bin/env python3
"""Run Linux or a raw bare-metal binary on the FPGA CPU/cache RTL.

This does not model SDRAM/CDC or FPGA timing. No hardware is accessed.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
import sys
sys.path.insert(0, str(ROOT / "scripts"))
from fpga_root import fpga_root
p = argparse.ArgumentParser(description=__doc__)
p.add_argument("--verilator", default=shutil.which("verilator"))
source = p.add_mutually_exclusive_group()
source.add_argument("--images", type=Path, help="Linux images (default: build/images)")
source.add_argument("--binary", type=Path, help="raw bare-metal .bin, not ELF or Linux bFLT")
p.add_argument("--base", type=lambda value: int(value, 0), default=0x1000,
               help="bare-metal load address (default: 0x1000)")
p.add_argument("--entry", type=lambda value: int(value, 0),
               help="bare-metal entry address (default: load address)")
p.add_argument("--cycles", type=int,
               help="cycle limit (default: Linux 8 billion, bare metal 10 million)")
p.add_argument("--stop-on", help="stop successfully on this UART text; fail if it never appears")
p.add_argument("--latency", type=int, default=3, help="AXI read response delay in cycles")
p.add_argument("--build-only", action="store_true")
p.add_argument("--commands", type=Path, help="paced UART input lines, starting with root login")
p.add_argument("--rtl", type=Path, default=fpga_root(ROOT) / "rtl")
args = p.parse_args()
args.images = args.images or ROOT / "build/images"
args.cycles = args.cycles if args.cycles is not None else (10_000_000 if args.binary else 8_000_000_000)
args.entry = args.base if args.entry is None else args.entry
if args.stop_on == "":
    p.error("--stop-on must not be empty")
if args.binary and args.commands:
    p.error("--commands requires Linux login/shell prompts")
if not args.build_only:
    if args.binary:
        try:
            size = args.binary.stat().st_size
            with args.binary.open("rb") as binary:
                magic = binary.read(4)
        except OSError as error:
            p.error(str(error))
        if magic in (b"\x7fELF", b"bFLT"):
            p.error("use a raw .bin; convert a bare-metal ELF with objcopy -O binary")
        if size < 2 or args.base % 2 or args.entry % 2:
            p.error("binary must contain an instruction; base and entry must be 2-byte aligned")
        if not (0 <= args.base < args.base + size <= 0x4000 or
                0x10000000 <= args.base < args.base + size <= 0x14000000):
            p.error("binary must fit in 16 KiB BRAM or 64 MiB SDRAM")
        if not args.base <= args.entry <= args.base + size - 2:
            p.error("entry must lie inside the loaded binary")
        if args.base < 8 and args.entry != 0:
            p.error("the reset jump would overlap the binary; load at 0x1000 or above")
    else:
        for name in ("Image", "entry.bin", "zcore.dtb"):
            if not (args.images / name).is_file():
                p.error(f"missing Linux image: {args.images / name}")
if not args.verilator or not shutil.which(args.verilator):
    p.error("install Verilator or supply --verilator PATH")
if args.cycles < 1 or args.latency < 0:
    p.error("cycles must be positive and latency nonnegative")
rtl = args.rtl.resolve()
if not (rtl / "z_core_control_u.v").is_file():
    p.error(f"missing Linux-capable RTL: {rtl}")
out = ROOT / "build/linux-sim"
out.mkdir(parents=True, exist_ok=True)
files = sorted(f for f in rtl.glob("z_core_*.v") if f.name not in
               ("z_core_top_model.v", "z_core_32b_timer.v"))
cmd = [args.verilator, "-Wno-fatal", "--unroll-count", "16384",
       "--unroll-stmts", "1000000", "--cc", "--exe", "--top-module", "linux_sim",
       "--Mdir", str(out), "-I" + str(rtl.parent), str(ROOT / "hardware/linux-sim.sv"),
       *map(str, files), str(rtl / "axil_master.v"), str(ROOT / "hardware/linux-sim.cpp")]
with (out / "build.log").open("w") as log:
    subprocess.run(cmd, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, check=True)
    subprocess.run(["make", "-C", str(out), "-f", "Vlinux_sim.mk", "-j4"],
                   stdout=log, stderr=subprocess.STDOUT, check=True)
model_sources = [ROOT / 'hardware/linux-sim.sv', ROOT / 'hardware/linux-sim.cpp', *files, rtl / 'axil_master.v', *sorted(rtl.glob('*.vh'))]
(out / 'source-manifest.json').write_text(json.dumps({
    'source_sha256': {os.path.relpath(f, ROOT): hashlib.sha256(f.read_bytes()).hexdigest() for f in model_sources},
    'binary_sha256': hashlib.sha256((out / 'Vlinux_sim').read_bytes()).hexdigest()}, indent=2)+'\n')
if not args.build_only:
    if args.binary:
        command = [str(out / "Vlinux_sim"), "--binary", str(args.binary.resolve()),
                   str(args.base), str(args.entry), str(args.latency), str(args.cycles),
                   args.stop_on or ""]
    else:
        command = [str(out / "Vlinux_sim"), str(args.images.resolve()),
                   str(args.latency), str(args.cycles),
                   str(args.commands.resolve()) if args.commands else "", args.stop_on or ""]
    env = dict(os.environ)
    env.setdefault('ZCORE_SIM_IDLE_CYCLES', '6000000000')
    subprocess.run(command, cwd=out, check=True, env=env)
