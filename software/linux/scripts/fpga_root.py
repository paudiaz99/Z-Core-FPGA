"""Find the Quartus tree.

The Linux sources live in Z-Core-FPGA/software/linux, so the project is two
levels up. ZCORE_FPGA_DIR still overrides that. A sibling checkout named
Z-Core-FPGA is used when this tree is not inside the FPGA repository.
"""
import os
from pathlib import Path


def fpga_root(linux_root: Path) -> Path:
    env = os.environ.get("ZCORE_FPGA_DIR")
    if env:
        return Path(env).resolve()
    linux_root = linux_root.resolve()
    nested = linux_root.parent.parent
    if (nested / "Z-Core.qpf").is_file():
        return nested
    return (linux_root.parent / "Z-Core-FPGA").resolve()
