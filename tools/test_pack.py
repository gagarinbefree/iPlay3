"""Verify that packaging preserves signed bytes and never relies on Mac file ownership."""
import plistlib
import tempfile
from pathlib import Path
import unittest
import pack
from ipad import update


class DebTests(unittest.TestCase):
    def test_round_trip(self):
        with tempfile.TemporaryDirectory() as tmp:
            app = Path(tmp) / "iPlay3.app"
            expected = {}
            for name in update.APP_FILES:
                file = app / name.removeprefix(update.APP)
                file.parent.mkdir(parents=True, exist_ok=True)
                payload = plistlib.dumps({"CFBundleIdentifier": update.PACKAGE}) if file.name == "Info.plist" else b"abc"
                file.write_bytes(payload)
                expected[name] = payload
            package = pack.deb(app, b"Package: io.github.gagarinbefree.iplay3\n")
            self.assertEqual(update.contents(package), expected)
            self.assertEqual(pack.deb(app, b"Package: io.github.gagarinbefree.iplay3\n"), package)
            (app / "other.txt").write_text("extra")
            with self.assertRaisesRegex(ValueError, "other.txt"):
                update.contents(pack.deb(app, b"Package: io.github.gagarinbefree.iplay3\n"))
