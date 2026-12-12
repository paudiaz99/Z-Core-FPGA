import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class Oledmon(unittest.TestCase):
    def test_logic(self):
        binary = Path("/tmp/test_oledmon")
        build = subprocess.run(
            ["gcc", "-std=c11", "-Wall", "-Wextra", "-Werror", "-o", str(binary),
             str(ROOT / "tests/test_oledmon.c"),
             str(ROOT / "userspace/oledmon_logic.c")],
            capture_output=True, text=True)
        self.assertEqual(build.returncode, 0, build.stderr)
        run = subprocess.run([str(binary)], capture_output=True, text=True)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual(run.stdout.strip(), "ok")

    def test_daemon_is_silent(self):
        text = (ROOT / "userspace/oledmon.c").read_text()
        for token in ("printf", "fprintf", "perror", "puts(", "syslog"):
            self.assertNotIn(token, text)

    def test_both_images_enable_it(self):
        for name in ("configs/zcore_defconfig", "configs/zcore_poke_defconfig"):
            self.assertIn("BR2_PACKAGE_ZCORE_OLEDMON=y", (ROOT / name).read_text())

    def test_gpio_node_matches_the_wired_pins(self):
        dts = (ROOT / "board/zcore/zcore.dts").read_text()
        self.assertIn('compatible = "zcore,gpio"', dts)
        self.assertIn("reg = <0x04001000 0x1000>", dts)
        driver = (ROOT / "drivers/gpio-zcore.c").read_text()
        self.assertIn("0x04001000", driver)
        self.assertIn('"zcore,gpio"', driver)
        self.assertIn('"zcore-gpio"', driver)
        header = (ROOT / "userspace/oledmon_logic.h").read_text()
        self.assertIn("OLED_SDA_BIT 10", header)
        self.assertIn("OLED_SCL_BIT 9", header)

    def test_boot_script_discards_output(self):
        script = (ROOT / "board/zcore/rootfs-overlay/etc/init.d/S50oledmon").read_text()
        self.assertIn("/usr/bin/oledmon", script)
        self.assertIn(">/dev/null 2>&1", script)
        self.assertIn("[ -x /usr/bin/oledmon ]", script)


if __name__ == "__main__":
    unittest.main()
