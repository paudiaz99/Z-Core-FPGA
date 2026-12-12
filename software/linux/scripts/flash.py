#!/usr/bin/env python3
"""Report flash capacity or prepare/program the existing UART recovery configuration."""
import argparse
import gzip
import hashlib
import json
from pathlib import Path
import shlex
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
UFM_BYTES = 65536
MAX_USER_BYTES = 753664
DEFAULT_POF = ROOT / "build/flash/Z-Core-uart-recovery.pof"


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def capacity(images):
    image = (images / "Image").read_bytes()
    return {"device": "10M50DAF484C7G", "kernel_and_initramfs_bytes": len(image),
            "kernel_and_initramfs_gzip_bytes": len(gzip.compress(image, mtime=0)),
            "dedicated_ufm_bytes": UFM_BYTES, "maximum_user_flash_bytes_other_modes": MAX_USER_BYTES,
            "current_mode": "SINGLE IMAGE WITH ERAM", "current_mode_ufm_bytes": UFM_BYTES,
            "standalone_linux_boot_supported": False, "linux_persistent_storage_supported": False,
            "requires": "external nonvolatile storage, controller, startup loader and Linux storage driver"}


def verified_recovery(pof):
    metadata = json.loads(pof.with_suffix(".json").read_text())
    if (metadata.get("purpose") != "uart-recovery" or metadata.get("contains_linux") is not False
            or metadata.get("pof_sha256") != digest(pof)):
        raise ValueError("POF is not the matching, checksummed UART recovery artifact")
    return metadata


def tool(name, directory):
    path = str(directory / name) if directory else shutil.which(name)
    if not path or not Path(path).is_file():
        raise ValueError(f"Add {name} to PATH or supply --quartus-bin")
    return path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", nargs="?", choices=("status", "prepare-recovery", "program-recovery"), default="status")
    parser.add_argument("--images", type=Path, default=ROOT / "build/images")
    parser.add_argument("--sof", type=Path, default=ROOT / "build/images/Z-Core.sof")
    parser.add_argument("--pof", type=Path, default=DEFAULT_POF)
    parser.add_argument("--quartus-bin", type=Path)
    parser.add_argument("--cable", default="USB-Blaster")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    try:
        if args.action == "status":
            print(json.dumps(capacity(args.images), indent=2))
            print("Internal flash can retain the FPGA configuration, but cannot hold this Linux image.")
            print("The existing SOF starts the UART upload ROM. A POF made from it will still require uploads.")
            return
        pof = args.pof.resolve()
        if pof.suffix != ".pof":
            raise ValueError("Output must have the .pof extension")
        if args.action == "prepare-recovery":
            sof = args.sof.resolve()
            if not sof.is_file() or sof.suffix != ".sof":
                raise ValueError("Input must be an existing .sof")
            command = [tool("quartus_cpf", args.quartus_bin), "-c", "-o", "memory_map_file=on",
                       "-o", "enable_verify_protect=off", "-o", "enable_encrypted_POF_only=off",
                       str(sof), str(pof)]
            print("UART recovery configuration only; this does not embed Linux or provide persistence.", flush=True)
            print(shlex.join(command), flush=True)
            if args.dry_run:
                return
            pof.parent.mkdir(parents=True, exist_ok=True)
            source_hash = digest(sof)
            subprocess.run(command, check=True)
            if source_hash != digest(sof):
                raise ValueError("Input SOF changed during conversion")
            metadata = {"purpose": "uart-recovery", "contains_linux": False,
                        "power_on_behavior": "wait for UART software upload",
                        "sof_sha256": source_hash, "pof_sha256": digest(pof),
                        "verified_on_hardware": False}
            pof.with_suffix(".json").write_text(json.dumps(metadata, indent=2) + "\n")
            print(f"Prepared {pof}; no board accessed.")
        else:
            verified_recovery(pof)
            command = [tool("quartus_pgm", args.quartus_bin), "-c", args.cable,
                       "-m", "JTAG", "-o", f"pv;{pof}@1"]
            print("This replaces internal FPGA configuration flash with the UART upload ROM.", flush=True)
            print("Linux will still require a UART upload after power-on; this is not standalone Linux.", flush=True)
            print(shlex.join(command), flush=True)
            if not args.dry_run:
                subprocess.run(command, check=True)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
