import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("fpga_model", ROOT / "scripts/fpga_model.py")
model_check = importlib.util.module_from_spec(spec)
spec.loader.exec_module(model_check)


class CachedModelOwnership(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.fpga = self.root / "Z-Core-FPGA"
        (self.fpga / "rtl").mkdir(parents=True)
        self.source = self.fpga / "rtl/core.v"
        self.source.write_text("module core; endmodule\n")
        self.model = self.root / "Vlinux_sim"
        self.model.write_bytes(b"model")
        self.record(self.source)

    def record(self, source):
        self.manifest = {
            "binary_sha256": hashlib.sha256(self.model.read_bytes()).hexdigest(),
            "source_sha256": {str(source.relative_to(self.root)):
                              hashlib.sha256(source.read_bytes()).hexdigest()},
        }
        (self.root / "source-manifest.json").write_text(json.dumps(self.manifest))

    def check(self):
        return model_check.validate_model(self.model, self.root, self.fpga)

    def test_current_fpga_model_is_accepted(self):
        self.assertEqual(self.check(), self.manifest)

    def test_changed_fpga_source_requires_rebuild(self):
        self.source.write_text("module different; endmodule\n")
        with self.assertRaisesRegex(ValueError, "stale simulation source"):
            self.check()

    def test_recorded_private_rtl_copy_is_rejected(self):
        foreign = self.root / "private-core.v"
        foreign.write_bytes(self.source.read_bytes())
        self.record(foreign)
        with self.assertRaisesRegex(ValueError, "outside Z-Core-FPGA"):
            self.check()

    def test_changed_simulator_binary_is_rejected(self):
        self.model.write_bytes(b"different binary")
        with self.assertRaisesRegex(ValueError, "binary differs"):
            self.check()
