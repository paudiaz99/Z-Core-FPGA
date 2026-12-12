#!/usr/bin/env python3
"""Run CPU/cache regressions on the shipped FPGA RTL without accessing hardware."""
import argparse
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
p = argparse.ArgumentParser(description=__doc__)
p.add_argument("suite", nargs="?", choices=("all", "boot", "control", "mshr-counter", "fencei", "trap", "linux", "stall", "counter", "usercounter", "decompressor", "fetch", "compressed", "branch", "ras", "cache", "bst", "bst-split", "cdc", "soc", "bus", "memstress"), default="all")
p.add_argument("--cross", default="riscv32-unknown-elf-")
p.add_argument("--legacy", action="store_true", help="Check the blocking fallback (MSHR_EN=0)")
p.add_argument("--define", action="append", default=[], help="extra Verilog define for the core benches, e.g. RAM_SLOW_RESP")
a = p.parse_args()
out = ROOT / ("build/rtl-tests-legacy" if a.legacy else "build/rtl-tests")
if a.define:
    out = out.with_name(out.name + "-" + "-".join(d.lower() for d in a.define))
out.mkdir(parents=True, exist_ok=True)
rtl = ROOT / "rtl"
tests = ROOT / "tests/rtl"
names = {"control": "z_core_control_u_tb", "mshr-counter": "z_core_control_u_tb", "fencei": "z_core_control_u_tb", "trap": "z_core_trap_tb",
         "linux": "z_core_linux_tb", "stall": "z_core_stall_tb", "counter": "z_core_counter_tb", "usercounter": "z_core_usercounter_tb",
         "decompressor": "z_core_decompressor_tb", "fetch": "z_core_fetch_buffer_tb",
         "compressed": "z_core_compressed_tb", "branch": "z_core_branch_pred_tb",
         "ras": "z_core_ras_tb", "cache": "dcache_held_refill",
         "bst": "axi_bst_adapter_tb", "bst-split": "axi_bst_adapter_tb", "cdc": "bst_cdc_tb", "soc": "soc_bus_tb", "bus": "axi_burst_tb"}
standalone = {
    "bst": ([rtl / "axi_bst_adapter.v", rtl / "bst_arb2.v"], [], "AXI_BST_ADAPTER_OK"),
    "bst-split": ([rtl / "axi_bst_adapter.v", rtl / "bst_arb2.v"], ["-DSPLIT_WRITES"], "AXI_BST_ADAPTER_OK"),
    "cdc": ([rtl / "axi_bst_adapter.v", rtl / "bst_arb2.v", rtl / "bst_cdc.v"], [], "BST_CDC_OK"),
    "soc": ([rtl / n for n in ("axil_master.v", "axil_interconnect.v", "axi_bst_adapter.v", "bst_arb2.v", "bst_cdc.v")]
            + [tests / "axil_ram.v"], [], "SOC_BUS_OK"),
    "bus": ([rtl / n for n in ("axil_master.v", "axil_interconnect.v", "arbiter.v", "priority_encoder.v", "axi_mem.v")],
            ["-DBYTE_LANE_RAM"], "PASS: axi burst bus"),
}
sources = [str(f) for f in sorted(rtl.glob("z_core_*.v"))
           if f.name != "z_core_top_model.v"]
sources.extend(str(rtl / name) for name in
               ("arbiter.v", "priority_encoder.v", "axil_master.v",
                "axil_interconnect.v", "axil_uart.v", "axil_gpio.v", "axil_timer.v"))
sources.append(str(tests / "axil_ram.v"))
if a.legacy:
    candidate = out / "control-blocking.v"
    candidate.write_text((rtl / "z_core_control_u.v").read_text().replace("parameter MSHR_EN = 1", "parameter MSHR_EN = 0"))
    sources = [str(candidate) if Path(source).name == "z_core_control_u.v" else source for source in sources]
for suite in (["boot", *names, "memstress"] if a.suite == "all" else [a.suite]):
    if suite == "boot":
        subprocess.run(["python3", str(ROOT / "scripts/test-boot-rom.py")],
                       cwd=ROOT, check=True, timeout=250)
        continue
    if suite == "memstress":
        if not a.legacy:
            subprocess.run(["python3", str(ROOT / "scripts/test-memstress.py"), "--seeds", "2", "--ops", "2000",
                            "--cross", a.cross, "--keep", str(out / "memstress")],
                           cwd=ROOT, check=True, timeout=3000)
        continue
    name = names[suite]
    if suite in standalone:
        srcs, defs, ok = standalone[suite]
        exe = out / f"{suite}.vvp"
        with (out / f"{suite}-compile.log").open("w") as log:
            subprocess.run(["iverilog", "-g2012", *defs, "-I", str(rtl), "-s", name, "-o", str(exe),
                            *map(str, srcs), str(tests / f"{name}.sv")],
                           cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, check=True)
        with (out / f"{suite}.log").open("w") as log:
            subprocess.run(["vvp", str(exe)], cwd=out, stdout=log, stderr=subprocess.STDOUT,
                           check=True, timeout=180)
        result = (out / f"{suite}.log").read_text()
        if ok not in result or any(m in result for m in ("[FAIL]", "TIMEOUT", "SOME TESTS FAILED")):
            raise SystemExit(f"FAILED: {out / (suite + '.log')}")
        print("\n".join(result.splitlines()[-3:]))
        continue
    base = "z_core_linux_tb" if suite in ("stall", "counter", "usercounter") else name
    text = (tests / ("dcache-held-refill.sv" if suite == "cache" else f"{base}.sv")).read_text()
    if suite in ("stall", "counter", "usercounter"):
        text = text[:text.index("    reg [4095:0] linux_hex;")]
        text = text.replace("module z_core_linux_tb;", "module " + name + ";")
        text += (tests / ("user-counters.svh" if suite == "usercounter" else "dcache-counter.svh" if suite == "counter" else "write-buffer-stall.svh")).read_text() + "\nendmodule\n"
    text = text.replace("wait_cycles(5);", "wait_cycles(DATA_CACHE_DEPTH + 5);")
    if suite == "trap":
        text = text.replace("wait_cycles(8);", "wait_cycles(DATA_CACHE_DEPTH + 8);")
    text = text.replace('$dumpfile("z_core_control_u_tb.vcd");', "")
    text = text.replace("$dumpvars(0, z_core_control_u_tb);", "")
    tb = out / f"{suite}.sv"
    tb.write_text(text)
    if suite in ("linux", "counter", "usercounter"):
        compiler = shutil.which(a.cross + "gcc")
        if not compiler:
            p.error("Linux architecture tests need a RISC-V compiler; set --cross PREFIX")
        stem = "user-counters" if suite == "usercounter" else "dcache-counter" if suite == "counter" else "linux-entry-test"
        source = "user-counters.S" if suite == "usercounter" else "dcache-counter.S" if suite == "counter" else "linux-entry.S"
        elf = out / (stem + ".elf")
        subprocess.run([compiler, "-march=rv32ima_zicsr_zifencei", "-mabi=ilp32",
                        "-nostdlib", "-nostartfiles", "-Wl,--build-id=none",
                        "-T", str(tests / "test.ld"), "-o", str(elf),
                        str(tests / source)], check=True)
        subprocess.run(["python3", str(ROOT / "scripts/elf2hex.py"), str(elf),
                        str(out / (stem + ".hex")), "4096"], check=True)
    exe = out / f"{suite}.vvp"
    with (out / f"{suite}-compile.log").open("w") as log:
        subprocess.run(["iverilog", "-g2012", *(["-DNO_MSHR"] if a.legacy else []), *("-D" + d for d in a.define),
                        "-I", str(ROOT), "-I", str(rtl), "-I", str(tests),
                        "-s", name, "-o", str(exe), *sources, str(tb)],
                       cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, check=True)
    command = ["vvp", str(exe)]
    if suite == "mshr-counter":
        command.extend(["+mshr-only", "+mshr-counters-only"])
    if suite == "fencei":
        command.append("+fencei-only")
    if suite in ("linux", "counter", "usercounter"):
        key = "counter_hex" if suite in ("counter", "usercounter") else "linux_hex"
        command.append(f"+{key}={out / (stem + '.hex')}")
    with (out / f"{suite}.log").open("w") as log:
        subprocess.run(command, cwd=out, stdout=log, stderr=subprocess.STDOUT,
                       check=True, timeout=180)
    result = (out / f"{suite}.log").read_text()
    if any(marker in result for marker in ("[FAIL]", "[PERF-FAIL]", "TIMEOUT", "Timeout!", "SOME TESTS FAILED")):
        raise SystemExit(f"FAILED: {out / (suite + '.log')}")
    print("\n".join(result.splitlines()[-14:]))

if a.suite == "all" and not a.legacy:
    for suite in ("control", "mshr-counter", "counter", "usercounter"):
        subprocess.run(["python3", str(Path(__file__).resolve()), suite, "--legacy", "--cross", a.cross],
                       cwd=ROOT, check=True, timeout=300)
