import hashlib
import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


def module(name, filename):
    spec = importlib.util.spec_from_file_location(name, ROOT / "scripts" / filename)
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


flash = module("flash", "flash.py")
fpga = module("build_fpga", "build-fpga.py")


class FlashWorkflow(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name)
        self.pof = self.path / "recovery.pof"
        self.pof.write_bytes(b"test configuration")
        self.metadata = {"purpose": "uart-recovery", "contains_linux": False,
                         "pof_sha256": hashlib.sha256(self.pof.read_bytes()).hexdigest()}
        self.pof.with_suffix(".json").write_text(json.dumps(self.metadata))

    def test_changed_pof_cannot_be_programmed(self):
        self.pof.write_bytes(b"changed configuration")
        with self.assertRaisesRegex(ValueError, "checksummed"):
            flash.verified_recovery(self.pof)

    def test_linux_claim_cannot_be_programmed_as_recovery(self):
        self.metadata["contains_linux"] = True
        self.pof.with_suffix(".json").write_text(json.dumps(self.metadata))
        with self.assertRaisesRegex(ValueError, "recovery"):
            flash.verified_recovery(self.pof)

    def test_program_dry_run_does_not_access_hardware(self):
        sentinel = self.path / "hardware-accessed"
        programmer = self.path / "quartus_pgm"
        programmer.write_text(f"#!/usr/bin/env python3\nfrom pathlib import Path\nPath({str(sentinel)!r}).touch()\n")
        programmer.chmod(0o755)
        result = subprocess.run(["python3", str(ROOT / "scripts/flash.py"),
                                 "program-recovery", "--dry-run", "--pof", str(self.pof),
                                 "--quartus-bin", str(self.path)], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("not standalone Linux", result.stdout)
        self.assertFalse(sentinel.exists())

    def test_capacity_does_not_claim_linux_is_embedded(self):
        (self.path / "Image").write_bytes(bytes(flash.MAX_USER_BYTES + 1))
        result = flash.capacity(self.path)
        self.assertFalse(result["standalone_linux_boot_supported"])
        self.assertFalse(result["linux_persistent_storage_supported"])

    def test_local_quartus_dependency_closure(self):
        self.assertGreater(fpga.validate(fpga.SOURCE), 30)
        self.assertFalse(fpga.SOURCE.is_relative_to(ROOT))

    def test_quartus_dependency_cannot_escape_project(self):
        (self.path / "Z-Core.qsf").write_text(
            'set_global_assignment -name VERILOG_FILE "../outside.v"\n')
        with self.assertRaisesRegex(ValueError, "outside project"):
            fpga.validate(self.path)


if __name__ == "__main__":
    unittest.main()
