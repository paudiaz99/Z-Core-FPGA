import importlib.util
from pathlib import Path
import struct
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("boot", Path(__file__).resolve().parents[1] / "scripts/boot.py")
boot = importlib.util.module_from_spec(spec)
spec.loader.exec_module(boot)

class UploadValidation(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name)
        image = bytearray(64)
        struct.pack_into("<QQ", image, 8, 0, 4096)
        image[56:60] = b"RSC\x05"
        (self.path / "Image").write_bytes(image)
        elf = bytearray(256)
        elf[:7] = b"\x7fELF\x01\x01\x01"
        struct.pack_into("<HH", elf, 16, 2, 243)
        struct.pack_into("<II", elf, 24, boot.RAM, 52)
        struct.pack_into("<I", elf, 36, 1)
        struct.pack_into("<HH", elf, 42, 32, 1)
        struct.pack_into("<8I", elf, 52, 1, 128, boot.RAM, 0, 64, 4096, 5, 4096)
        elf[128:192] = image
        (self.path / "vmlinux").write_bytes(elf)
        (self.path / "entry.bin").write_bytes(b"\x13\0\0\0")
        dtb = bytearray(40)
        struct.pack_into(">II", dtb, 0, 0xd00dfeed, 40)
        (self.path / "zcore.dtb").write_bytes(dtb)

    def test_valid(self):
        self.assertEqual([x['address'] for x in boot.validate(self.path)],
                         [boot.RAM, boot.SHIM, boot.DTB])

    def mutate(self, name, offset, fmt, value):
        data = bytearray((self.path / name).read_bytes())
        struct.pack_into(fmt, data, offset, value)
        (self.path / name).write_bytes(data)

    def test_wrong_kernel_address(self):
        self.mutate("vmlinux", 24, "<I", 0x80000000)
        with self.assertRaisesRegex(ValueError, "linked at SDRAM"):
            boot.validate(self.path)

    def test_uncompressed_isa(self):
        self.mutate("vmlinux", 36, "<I", 0)
        with self.assertRaisesRegex(ValueError, "with C"):
            boot.validate(self.path)

    def test_bss_overlap(self):
        self.mutate("vmlinux", 52 + 20, "<I", 0x4000000)
        with self.assertRaisesRegex(ValueError, "overlaps"):
            boot.validate(self.path)

    def test_mismatched_image(self):
        self.mutate("Image", 0, "<I", 123)
        with self.assertRaisesRegex(ValueError, "does not match"):
            boot.validate(self.path)

    def test_truncated_dtb(self):
        self.mutate("zcore.dtb", 4, ">I", 400)
        with self.assertRaisesRegex(ValueError, "DTB size"):
            boot.validate(self.path)

    def test_oversized_shim(self):
        (self.path / "entry.bin").write_bytes(bytes(65537))
        with self.assertRaisesRegex(ValueError, "shim size"):
            boot.validate(self.path)

    def test_dry_run_never_invokes_uploader(self):
        import subprocess
        fpga = self.path / "fpga/software"
        fpga.mkdir(parents=True)
        sentinel = self.path / "hardware-touched"
        (fpga / "upload.py").write_text(f"from pathlib import Path\nPath({str(sentinel)!r}).touch()\n")
        result = subprocess.run(["python3", str(Path(boot.__file__)), "--images", str(self.path),
                                 "--fpga-repo", str(fpga.parent), "--upload-baud", "312500"], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Dry run", result.stdout)
        self.assertIn("--upload-baud 312500 --console-baud 115200", result.stdout)
        self.assertFalse(sentinel.exists())

    def test_relocated_boot_defaults_to_its_local_uploader(self):
        import subprocess
        scripts = self.path / "scripts"
        scripts.mkdir()
        local_boot = scripts / "boot.py"
        local_boot.write_bytes(Path(boot.__file__).read_bytes())
        sentinel = self.path / "hardware-touched"
        local_upload = scripts / "upload.py"
        local_upload.write_text(f"from pathlib import Path\nPath({str(sentinel)!r}).touch()\n")
        result = subprocess.run(["python3", str(local_boot), "--images", str(self.path)],
                                capture_output=True, text=True, cwd=self.path)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(str(local_upload), result.stdout)
        self.assertFalse(sentinel.exists())
