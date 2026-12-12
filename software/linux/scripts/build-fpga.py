#!/usr/bin/env python3
"""Check or compile the local Linux-capable Quartus project without board access."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
from fpga_root import fpga_root
SOURCE = fpga_root(ROOT)


def source_files(project):
    """Hardware inputs owned by Z-Core-FPGA, excluding generated outputs."""
    return sorted({project / name for name in ("Z-Core.qsf", "Z-Core.qpf", "Z-Core.sdc")}
                  | {p for p in (project / "rtl").rglob("*") if p.is_file()}
                  | set((project / "software/bootloader").glob("bootloader_byte*.mif")))


def validate(project):
    dependencies = []
    for line in (project / "Z-Core.qsf").read_text().splitlines():
        if not line.startswith("set_global_assignment "):
            continue
        fields = shlex.split(line)
        if len(fields) < 4 or fields[:2] != ["set_global_assignment", "-name"]:
            continue
        if fields[2] in {"VERILOG_FILE", "VERILOG_INCLUDE_FILE", "QIP_FILE", "SDC_FILE", "SEARCH_PATH"}:
            path = Path(fields[3])
            full = (project / path).resolve()
            if path.is_absolute() or not full.is_relative_to(project.resolve()) or not full.exists():
                raise ValueError(f"Quartus dependency is missing or outside project: {path}")
            dependencies.append(full)
    for qip in [path for path in dependencies if path.suffix == ".qip"]:
        for line in qip.read_text().splitlines():
            if "-name VERILOG_FILE" not in line and "-name MISC_FILE" not in line:
                continue
            match = re.search(r'\[file join \$::quartus\(qip_path\) "([^"]+)"\]', line)
            if not match:
                raise ValueError(f"Unrecognized QIP dependency: {line}")
            full = (qip.parent / match[1]).resolve()
            if not full.is_relative_to(project.resolve()) or not full.is_file():
                raise ValueError(f"QIP dependency is missing or outside project: {line}")
    lanes = re.findall(r'parameter INIT_FILE_\d\s*=\s*"([^"]+)"',
                       (project / "rtl/z_core_top_model.v").read_text())
    if len(lanes) != 4:
        raise ValueError("Expected four ROM byte lanes")
    for lane in lanes:
        full = (project / lane).resolve()
        if not full.is_relative_to(project.resolve()) or not full.is_file():
            raise ValueError(f"Missing local ROM lane: {lane}")
    return len(dependencies)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--action", choices=("check", "elaborate", "build"), default="check")
    parser.add_argument("--output", type=Path, default=ROOT / "build/fpga")
    parser.add_argument("--quartus-bin", type=Path)
    parser.add_argument("--touch-adc", action="store_true",
                        help="opt-in onboard ADC touch candidate; requires verified analog wiring")
    args = parser.parse_args()
    try:
        count = validate(SOURCE)
        print(f"Z-Core-FPGA source: {SOURCE}; {count} dependencies and four ROM lanes checked.", flush=True)
        if args.action == "check":
            return
        output = args.output.resolve()
        if output == SOURCE or output.is_relative_to(SOURCE) or SOURCE.is_relative_to(output):
            raise ValueError("Build output must be separate from the source project")
        toolname = "quartus_map" if args.action == "elaborate" else "quartus_sh"
        tool = str(args.quartus_bin / toolname) if args.quartus_bin else shutil.which(toolname)
        if not tool or not Path(tool).is_file():
            raise ValueError("Add Quartus bin to PATH or supply --quartus-bin")
        shutil.copytree(SOURCE, output, dirs_exist_ok=True,
                        ignore=shutil.ignore_patterns(".git", "db", "incremental_db", "output_files",
                                                     "build", "logs", "__pycache__", "*.o", "*.elf", "*.lst", "*.map"))
        if args.touch_adc:
            qsf = output / 'Z-Core.qsf'
            qsf.write_text(qsf.read_text() + '\nset_global_assignment -name VERILOG_MACRO "ZCORE_TOUCH_ADC=1"\n')
            sdc = output / 'Z-Core.sdc'
            sdc.write_text(sdc.read_text() + '\ncreate_clock -name ADC_CLK_10 -period 100.000 [get_ports {ADC_CLK_10}]\nderive_pll_clocks\n')
        validate(output)
        hashes = {str(path.relative_to(SOURCE)): hashlib.sha256(path.read_bytes()).hexdigest()
                  for path in source_files(SOURCE)}
        manifest = output / "source-manifest.json"
        manifest.unlink(missing_ok=True)
        command = ([tool, "Z-Core", "--analysis_and_elaboration"] if args.action == "elaborate"
                   else [tool, "--flow", "compile", "Z-Core"])
        print(shlex.join(command), flush=True)
        subprocess.run(command, cwd=output, check=True)
        if args.action == "build":
            manifest.write_text(json.dumps(hashes, indent=2) + "\n")
            (output / "source-repository.json").write_text(json.dumps({
                "path": str(SOURCE), "role": "authoritative FPGA implementation",
                "touch_adc": args.touch_adc,
                "source_sha256": hashes}, indent=2) + "\n")
        print(f"Output: {output}; stage the matching bundle with make images or make poke-images.")
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
