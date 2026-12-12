"""Reject cached Linux simulation models that no longer match Z-Core-FPGA."""
import hashlib
import json
import os
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
from fpga_root import fpga_root
FPGA_SOURCE = fpga_root(ROOT)


def validate_model(model, root=ROOT, fpga_source=FPGA_SOURCE):
    model = Path(model).resolve()
    manifest = json.loads((model.parent / "source-manifest.json").read_text())
    if hashlib.sha256(model.read_bytes()).hexdigest() != manifest["binary_sha256"]:
        raise ValueError("simulation binary differs from its recorded build")
    has_fpga = False
    for name, digest in manifest["source_sha256"].items():
        source = (root / name).resolve()
        if not source.is_file() or hashlib.sha256(source.read_bytes()).hexdigest() != digest:
            raise ValueError(f"stale simulation source: {name}; rebuild with hardware/run-linux-sim.py --build-only")
        if source.suffix in (".v", ".vh") and not source.is_relative_to(fpga_source / "rtl"):
            raise ValueError(f"simulation uses RTL outside Z-Core-FPGA: {name}")
        has_fpga |= source.is_relative_to(fpga_source / "rtl")
    if not has_fpga:
        raise ValueError("simulation model was not built from Z-Core-FPGA; rebuild it")
    return manifest
