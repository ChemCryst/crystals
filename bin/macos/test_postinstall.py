import os
from pathlib import Path
import subprocess
import tempfile
import unittest


class PostinstallTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="crystals installer ")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.volume = self.root / "Target Volume"
        self.home = self.root / "User Home"
        self.demo = (
            self.volume
            / "Applications/Crystals.app/Contents/Resources/Crystals_Resources/demo"
        )
        self.demo.mkdir(parents=True)
        (self.demo / "example.txt").write_text("demo content")
        self.home.mkdir()

        mocks = {
            "/usr/bin/stat": 'printf "%s\\n" "$TEST_CONSOLE_USER"',
            "/usr/bin/dscl": 'printf "NFSHomeDirectory: %s\\n" "$TEST_HOME"',
            "/usr/bin/id": 'case "$1" in -u) echo 501;; -g) echo 20;; *) exit 1;; esac',
            "/usr/bin/ditto": 'cp -R "$1/." "$2/"',
            "/usr/sbin/chown": 'printf "%s\\n" "$@" > "$TEST_CHOWN_LOG"',
        }
        source = Path(__file__).with_name("postinstall").read_text()
        for index, (command, body) in enumerate(mocks.items()):
            mock = self.root / f"mock{index}"
            mock.write_text(f"#!/bin/sh\nset -eu\n{body}\n")
            mock.chmod(0o755)
            source = source.replace(command, f'"{mock}"')
        self.script = self.root / "postinstall"
        self.script.write_text(source)
        self.env = {
            **os.environ,
            "TEST_CONSOLE_USER": "testuser",
            "TEST_HOME": str(self.home),
            "TEST_CHOWN_LOG": str(self.root / "chown.log"),
        }

    def run_script(self, *args):
        return subprocess.run(
            ["/bin/sh", str(self.script), *args],
            env=self.env,
            text=True,
            capture_output=True,
        )

    def test_uses_installer_target_volume(self):
        result = self.run_script("/path/to/package.pkg", "/", f"{self.volume}/")
        self.assertEqual(result.returncode, 0, result.stderr)
        destination = self.home / "CRYSTALS Demo"
        self.assertEqual((destination / "example.txt").read_text(), "demo content")
        self.assertEqual(
            (self.root / "chown.log").read_text().splitlines(),
            ["-R", "501:20", str(destination)],
        )

    def test_missing_demo_reports_failure(self):
        result = self.run_script("/path/to/package.pkg", "/", str(self.root / "missing"))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("CRYSTALS demo folder not found", result.stderr)

    def test_missing_target_volume_reports_failure(self):
        result = self.run_script("/path/to/package.pkg", "/")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Installer target volume is required", result.stderr)

    def test_no_console_user_skips_demo_copy(self):
        self.env["TEST_CONSOLE_USER"] = "loginwindow"
        result = self.run_script("/path/to/package.pkg", "/", str(self.volume))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse((self.home / "CRYSTALS Demo").exists())


if __name__ == "__main__":
    unittest.main()
