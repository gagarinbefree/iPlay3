"""Verify that packaging preserves signed bytes and never relies on Mac file ownership."""
import plistlib
import tempfile
from pathlib import Path
import unittest
import pack
from ipad import update


class DebTests(unittest.TestCase):
    def test_refresh_is_restricted_to_the_mobile_icon_cache(self):
        import io
        import tarfile
        from unittest.mock import patch

        expected = b'#!/bin/sh\nif [ "$1" = configure ]; then\n    exec /bin/su mobile -c /usr/bin/uicache\nfi\n'
        with tempfile.TemporaryDirectory() as tmp:
            app = Path(tmp)
            control = b"Package: io.github.gagarinbefree.iplay3\n"
            data = pack.deb(app, control)
            start = data.index(b"control.tar.gz") + 60
            with tarfile.open(fileobj=io.BytesIO(data[start:]), mode="r:gz") as archive:
                self.assertEqual(archive.getnames(), ["./control", "./postinst"])
                info = archive.getmember("./postinst")
                self.assertEqual(info.mode, 0o755)
                self.assertEqual(archive.extractfile(info).read(), expected)
            with patch.object(pack, "ICON_REFRESH", expected.replace(b"uicache", b"changed")):
                with self.assertRaisesRegex(ValueError, "postinst"):
                    update.contents(pack.deb(app, control))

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
