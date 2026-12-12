"""Compile the production scan logic against deterministic audio routes."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class ScanTests(unittest.TestCase):
    def test_native_route_matrix(self):
        with tempfile.TemporaryDirectory() as tmp:
            exe = Path(tmp, "scan.exe" if sys.platform == "win32" else "scan")
            subprocess.run(["clang", "-std=c11", "-Wall", "-Wextra", "-Werror",
                            "-I", str(ROOT / "ios"), str(ROOT / "tools/rate_tests.c"),
                            "-o", str(exe)], cwd=tmp, check=True)
            subprocess.run([str(exe)], cwd=tmp, check=True)
