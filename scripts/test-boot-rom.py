#!/usr/bin/env python3
"""Boot the actual board wrapper/BRAM image until its UART banner appears."""
from pathlib import Path
import re
import shlex
import subprocess

ROOT = Path(__file__).resolve().parents[1]
out = ROOT / "build/boot-rom-test"
out.mkdir(parents=True, exist_ok=True)
for lane in range(4):
    mif = (ROOT / f"software/bootloader/bootloader_byte{lane}.mif").read_text()
    data = [None] * 4096
    for first, last, single, value in re.findall(
            r"(?:\[([0-9A-F]+)\.\.([0-9A-F]+)\]|([0-9A-F]+))\s*:\s*([0-9A-F]+)\s*;", mif):
        start = int(first or single, 16)
        end = int(last or single, 16)
        for address in range(start, end + 1):
            data[address] = int(value, 16)
    if any(value is None for value in data):
        raise SystemExit(f"Incomplete boot ROM byte lane {lane}")
    (out / f"boot-byte{lane}.hex").write_text("".join(f"{value:02x}\n" for value in data))

sources = []
includes = [ROOT, ROOT / "rtl"]
for line in (ROOT / "Z-Core.qsf").read_text().splitlines():
    if not line.startswith("set_global_assignment "):
        continue
    fields = shlex.split(line)
    if fields[:3] == ["set_global_assignment", "-name", "VERILOG_FILE"]:
        sources.append(ROOT / fields[3])
    elif fields[:3] == ["set_global_assignment", "-name", "SEARCH_PATH"]:
        includes.append(ROOT / fields[3])
exe = out / "boot-rom.vvp"
with (out / "compile.log").open("w") as log:
    subprocess.run(["iverilog", "-g2012", "-i", "-s", "boot_rom_tb", "-o", str(exe),
                    *[arg for path in includes for arg in ("-I", str(path))],
                    *map(str, sources), str(ROOT / "tests/rtl/boot_rom_tb.sv")],
                   cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, check=True, timeout=60)
with (out / "run.log").open("w") as log:
    subprocess.run(["vvp", str(exe)], cwd=out, stdout=log, stderr=subprocess.STDOUT,
                   check=True, timeout=180)
result = (out / "run.log").read_text()
if "BOOT_ROM_OK" not in result:
    raise SystemExit(f"Boot smoke test failed: {out / 'run.log'}")
print(result.strip())
