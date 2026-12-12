#!/usr/bin/env python3
"""Run random load/store programs (with FENCE.I code rewriting) on the FPGA RTL and check the results."""
import argparse
import concurrent.futures
import os
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RTL = ROOT / "rtl"
TESTS = ROOT / "tests/rtl"
LD = """
ENTRY(_start)
SECTIONS {
  . = 0x0;
  .text : { *(.text*) }
  . = 0x8000;
  .data : { *(.data*) }
}
"""


def elf_to_hex(elf, words=16384):
    data = elf.read_bytes()
    phoff = struct.unpack_from("<I", data, 28)[0]
    phsize, count = struct.unpack_from("<HH", data, 42)
    memory = bytearray(4 * words)
    for i in range(count):
        kind, offset, address, _, size, _, _, _ = struct.unpack_from("<8I", data, phoff + i * phsize)
        if kind == 1 and size:
            if address + size > len(memory):
                raise SystemExit("program exceeds bench RAM")
            memory[address:address + size] = data[offset:offset + size]
    return "".join(f"{w[0]:08x}\n" for w in struct.iter_unpack("<I", memory))


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--seeds", type=int, default=4)
    p.add_argument("--first", type=int, default=1)
    p.add_argument("--ops", type=int, default=3000)
    p.add_argument("--variants", default="default,nomshr")
    p.add_argument("--no-fencei", action="store_true", help="do not rewrite code")
    p.add_argument("--cross", default="riscv32-unknown-elf-")
    p.add_argument("--keep", help="directory to keep generated files in")
    p.add_argument("--jobs", type=int, default=max(1, (os.cpu_count() or 2) // 2))
    a = p.parse_args()
    flags = {"default": [], "nomshr": ["-DNO_MSHR"], "noprefetch": ["-DNO_IPREFETCH"]}
    work = Path(a.keep) if a.keep else Path(tempfile.mkdtemp(prefix="zcore-fpga-memstress-"))
    work.mkdir(parents=True, exist_ok=True)
    (work / "link.ld").write_text(LD)
    sources = [str(f) for f in sorted(RTL.glob("z_core_*.v")) if f.name != "z_core_top_model.v"]
    sources += [str(RTL / n) for n in ("arbiter.v", "priority_encoder.v", "axil_master.v", "axil_interconnect.v")]
    sources.append(str(TESTS / "axil_ram.v"))
    exes = {}
    for v in a.variants.split(","):
        exe = work / f"memstress_{v}.vvp"
        subprocess.run(["iverilog", "-g2012", "-I", str(ROOT), "-I", str(RTL), "-I", str(TESTS), *flags[v],
                        "-s", "z_core_memstress_tb", "-o", str(exe), *sources,
                        str(TESTS / "z_core_memstress_tb.sv")], cwd=ROOT, check=True)
        exes[v] = exe
    runs = []
    for seed in range(a.first, a.first + a.seeds):
        asm = work / f"s{seed}.S"
        exp = subprocess.run([sys.executable, str(TESTS / "gen-memstress.py"), "--seed", str(seed),
                              "--ops", str(a.ops), "--out", str(asm), *([] if a.no_fencei else ["--fencei"])],
                             check=True, capture_output=True, text=True).stdout.split()
        elf = work / f"s{seed}.elf"
        subprocess.run([a.cross + "gcc", "-march=rv32imac_zicsr_zifencei", "-mabi=ilp32", "-nostdlib",
                        "-nostartfiles", "-T", str(work / "link.ld"), "-o", str(elf), str(asm)], check=True)
        hexf = work / f"s{seed}.hex"
        hexf.write_text(elf_to_hex(elf))
        for v, exe in exes.items():
            for throttle in (0, seed * 7 + 3):
                runs.append((seed, v, exe, hexf, throttle, exp))

    def run(job):
        seed, v, exe, hexf, throttle, exp = job
        out = subprocess.run(["vvp", "-n", str(exe), f"+hex={hexf}", f"+throttle={throttle}"],
                             cwd=work, capture_output=True, text=True, timeout=1800).stdout
        line = next((l for l in out.splitlines() if l.startswith("MEMSTRESS")), "MEMSTRESS no output")
        ok = line.startswith("MEMSTRESS RESULT") and f"a={exp[0]}" in line and f"b={exp[1]}" in line
        return ok, (f'{"pass" if ok else "FAIL"}  seed {seed:3d} {v:10s} throttle {throttle:4d}  '
                    f'{line.replace("MEMSTRESS ", "")}  expect a={exp[0]} b={exp[1]}')

    fails = 0
    with concurrent.futures.ThreadPoolExecutor(a.jobs) as pool:
        for ok, text in pool.map(run, runs):
            fails += not ok
            print(text, flush=True)
    print(f'MEMSTRESS: {"ALL PASS" if not fails else f"{fails} FAILURES"} (files in {work})')
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()
