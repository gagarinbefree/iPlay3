"""Compile the playback code against the same pinned native decoder as the device."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class PlaybackTests(unittest.TestCase):
    def test_player(self):
        with tempfile.TemporaryDirectory() as tmp:
            exe = Path(tmp, "player.exe" if sys.platform == "win32" else "player")
            subprocess.run([sys.executable, "-B", "tools/flac_build.py", "test", str(exe)],
                           cwd=ROOT, check=True)
            subprocess.run([str(exe)], cwd=ROOT, check=True, timeout=30)
