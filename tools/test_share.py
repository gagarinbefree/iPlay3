"""Exercise the production SMB adapter using a deterministic in-memory transport."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class ShareTests(unittest.TestCase):
    def test_read_only_share_and_partial_reads(self):
        with tempfile.TemporaryDirectory() as tmp:
            exe = Path(tmp, "share.exe" if sys.platform == "win32" else "share")
            subprocess.run(["clang", "-std=c11", "-Wall", "-Wextra", "-Werror",
                            "-I", str(ROOT / "ios"), "-I", str(ROOT / "vendor"),
                            str(ROOT / "ios/MusicShare.c"), str(ROOT / "tools/share_tests.c"),
                            "-o", str(exe)], cwd=tmp, check=True)
            subprocess.run([str(exe)], cwd=tmp, check=True)
