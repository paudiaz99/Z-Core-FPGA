import contextlib
import importlib.util
import io
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

SCRIPTS = Path(__file__).resolve().parents[1] / "scripts"
sys.path.insert(0, str(SCRIPTS))
spec = importlib.util.spec_from_file_location("reboot", SCRIPTS / "reboot.py")
reboot = importlib.util.module_from_spec(spec)
spec.loader.exec_module(reboot)


class ResetUpload(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.path = Path(temp.name)
        self.sof = self.path / "known.sof"
        self.sof.write_bytes(b"test bitstream")
        self.programmer = self.path / "programmer"
        self.programmer.touch()
        self.programmer.chmod(0o755)

    def recover(self, replies, reprogram=False):
        calls = []

        def run(command, log):
            calls.append(command)
            status, output = replies.pop(0)
            log.write_bytes(output)
            return status

        with patch.object(reboot, "run_logged", side_effect=run):
            result = reboot.upload_with_recovery(
                ["upload"], self.path, str(self.programmer), self.sof,
                "USB-Blaster", reprogram)
        return result, calls

    def test_uart_reset_success_needs_no_programming(self):
        result, calls = self.recover([(0, b"Sync       : OK\nzcore login:")])
        self.assertEqual(result, 0)
        self.assertEqual(calls, [["upload"]])

    def test_missing_sync_reloads_and_retries_once(self):
        result, calls = self.recover([
            (1, b"Error: no sync response from bootloader."),
            (0, b"Configured"),
            (1, b"Error: no sync response from bootloader.")])
        self.assertEqual(result, 1)
        self.assertEqual(calls[0], ["upload"])
        self.assertEqual(calls[1][-1], f"p;{self.sof}")
        self.assertEqual(calls[2], ["upload"])
        self.assertTrue((self.path / "boot-run-attempt1.log").exists())

    def test_payload_failure_is_not_retried(self):
        result, calls = self.recover([(1, b"Sync       : OK\nError: checksum failed")])
        self.assertEqual(result, 1)
        self.assertEqual(calls, [["upload"]])

    def test_failed_programming_never_uploads(self):
        result, calls = self.recover([(1, b"JTAG failed")], reprogram=True)
        self.assertEqual(result, 1)
        self.assertEqual(len(calls), 1)
        self.assertEqual(calls[0][0], str(self.programmer))

    def test_dry_run_never_invokes_hardware(self):
        with patch.object(reboot.boot, "validate", return_value=[{"sha256": "test"}]), \
                patch.object(reboot.subprocess, "run") as run, \
                patch.object(reboot, "run_logged") as hardware, \
                contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(reboot.main(["--dry-run", "--port", "/missing"]), 0)
            run.assert_not_called()
            hardware.assert_not_called()

    def test_busy_uart_never_resets(self):
        port = self.path / "port"
        port.touch()
        with patch.object(reboot.boot, "validate", return_value=[{"sha256": "test"}]), \
                patch.object(reboot.shutil, "which", return_value="fuser"), \
                patch.object(reboot.subprocess, "run", return_value=
                             subprocess.CompletedProcess([], 0, "1234", "")), \
                patch.object(reboot, "run_logged") as hardware, \
                contextlib.redirect_stdout(io.StringIO()), \
                contextlib.redirect_stderr(io.StringIO()):
            with self.assertRaises(SystemExit) as raised:
                reboot.main(["--port", str(port)])
            self.assertEqual(raised.exception.code, 2)
            hardware.assert_not_called()

    def test_candidate_dry_run_uses_candidate_bitstream(self):
        output = io.StringIO()
        with patch.object(reboot.boot, "validate", return_value=[{"sha256": "test"}]), \
                patch.object(reboot, "run_logged") as hardware, \
                contextlib.redirect_stdout(output):
            self.assertEqual(reboot.main(["--images", str(self.path), "--reprogram", "--dry-run"]), 0)
            self.assertIn(f"FPGA reload before upload: {self.path / 'Z-Core.sof'}", output.getvalue())
            hardware.assert_not_called()

    def test_upload_rate_forwarded_without_hardware_access(self):
        output = io.StringIO()
        with patch.object(reboot.boot, "validate", return_value=[{"sha256": "test"}]), \
                patch.object(reboot, "run_logged") as hardware, \
                contextlib.redirect_stdout(output):
            self.assertEqual(reboot.main(["--dry-run", "--upload-baud", "312500"]), 0)
            self.assertIn("--upload-baud 312500", output.getvalue())
            hardware.assert_not_called()


if __name__ == "__main__":
    unittest.main()
