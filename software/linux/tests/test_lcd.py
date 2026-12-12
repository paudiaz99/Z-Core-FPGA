"""Exercise the actual kernel stream loops without a framebuffer staging copy."""
from pathlib import Path
import subprocess
import tempfile
import unittest
ROOT = Path(__file__).resolve().parents[1]
class LCDStream(unittest.TestCase):
    def test_formats_strides_bounds_and_faults(self):
        with tempfile.TemporaryDirectory() as directory:
            binary = Path(directory) / 'stream'
            subprocess.run(['cc', '-O2', '-std=gnu11', '-Wall', '-Wextra', '-Werror',
                            '-I' + str(ROOT / 'userspace/include'), str(ROOT / 'tests/lcd_stream.c'),
                            '-o', str(binary)], check=True)
            subprocess.run([str(binary)], check=True)
