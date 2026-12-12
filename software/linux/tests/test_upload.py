import importlib.util
import os
from pathlib import Path
import pty
import struct
import termios
import unittest
import fcntl
import tempfile
from unittest.mock import patch
from contextlib import ExitStack

spec = importlib.util.spec_from_file_location(
    "upload", Path(__file__).resolve().parents[1] / "scripts/upload.py")
upload = importlib.util.module_from_spec(spec)
spec.loader.exec_module(upload)


class SerialRate(unittest.TestCase):
    def test_exact_rate_and_console_restore(self):
        master, slave = pty.openpty()
        self.addCleanup(os.close, master)
        self.addCleanup(os.close, slave)
        upload.configure_port(slave, 312500)
        state = bytearray(44)
        fcntl.ioctl(slave, 0x802C542A, state, True)
        self.assertEqual(struct.unpack_from("=II", state, 36), (312500, 312500))
        self.assertEqual(upload.fpga_baud_div(312500), 10)
        upload.configure_port(slave, 115200)
        self.assertEqual(termios.tcgetattr(slave)[4:6],
                         [termios.B115200, termios.B115200])

    def test_unknown_rate_rejected(self):
        with self.assertRaises(ValueError):
            upload.configure_port(-1, 123456)

    def test_capture_stops_only_after_complete_split_marker(self):
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory) / "uart.log"
            with patch.object(upload.select, "select", return_value=([42], [], [])), \
                    patch.object(upload.os, "read", side_effect=[b"zcore lo", b"gin:"]) as read, \
                    patch.object(upload.sys, "stdout"):
                upload.capture_mode(42, 120, target, "zcore login:")
            self.assertEqual(read.call_count, 2)
            self.assertEqual(target.read_bytes(), b"zcore login:")

    def test_missing_ready_byte_still_requires_command_and_checksum_acks(self):
        for replies, expected in [
            ([upload.SYNC_ACK, upload.ACK, TimeoutError(), upload.ACK,
              upload.ACK, upload.ACK, upload.ACK], True),
            ([upload.SYNC_ACK, upload.ACK, TimeoutError(), upload.NAK], False),
            ([upload.SYNC_ACK, upload.ACK, TimeoutError(), upload.ACK,
              upload.ACK, upload.NAK], False),
        ]:
            with self.subTest(replies=replies), ExitStack() as stack:
                stack.enter_context(patch.object(upload, "recv_byte", side_effect=replies))
                write = stack.enter_context(patch.object(upload, "write_all"))
                stack.enter_context(patch.object(upload, "configure_port"))
                stack.enter_context(patch.object(upload, "drain"))
                stack.enter_context(patch.object(upload.time, "sleep"))
                stack.enter_context(patch.object(upload.termios, "tcdrain"))
                stack.enter_context(patch.object(upload.sys, "stdout"))
                self.assertEqual(upload.upload(42, [(0x10000000, b"test")],
                                               0x10000000, 312500), expected)
                entry = (42, struct.pack("<I", 0x10000000))
                self.assertEqual(entry in [call.args for call in write.call_args_list],
                                 expected)
