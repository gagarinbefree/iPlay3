import io
import plistlib
import tarfile
import unittest
from unittest.mock import Mock

import update


class UpdateTests(unittest.TestCase):
    """UpdateTests. Exercises package validation and installed-state checks for the USB updater."""
    def test_refuses_other_package_formats(self):
        """test_refuses_other_package_formats. Checks that non-Debian input raises ValueError."""
        with self.assertRaises(ValueError):
            update.contents(b"")

    def test_refuses_maintainer_scripts(self):
        """test_refuses_maintainer_scripts. Checks that a package containing postinst is rejected."""
        control = io.BytesIO()
        with tarfile.open(fileobj=control, mode="w:gz") as archive:
            archive.addfile(tarfile.TarInfo("./postinst"), io.BytesIO())
        raw = bytearray(b"!<arch>\n")
        for name, data in (("debian-binary", b"2.0\n"), ("control.tar.gz", control.getvalue()),
                           ("data.tar.gz", b"")):
            raw.extend(f"{name:<16}{0:<12}{0:<6}{0:<6}{'100644':<8}{len(data):<10}`\n".encode())
            raw.extend(data)
            if len(data) % 2:
                raw.extend(b"\n")
        with self.assertRaisesRegex(ValueError, "postinst"):
            update.contents(bytes(raw))

    def test_requires_matching_files_and_configured_package(self):
        """test_requires_matching_files_and_configured_package. Checks both device bytes and dpkg state."""
        device = Mock()
        info = plistlib.dumps({"CFBundleShortVersionString": "0.2.0", "CFBundleVersion": "4.1"})
        expected = {update.APP + "iPlay3": b"binary", update.APP + "Info.plist": info}
        prefix = b"Package: " + update.PACKAGE.encode()
        for state, version, result in (
            (b"install ok installed", b"0.2.0-4.1", True),
            (b"install ok unpacked", b"0.2.0-4.1", False),
            (b"install ok installed", b"0.1.0-3.1", False),
            (b"install ok installed", b"0.2.0-4.10", False),
        ):
            with self.subTest(state=state, version=version):
                # dpkg can still report the previous version while postinst is running.
                status = prefix + b"\nStatus: " + state + b"\nVersion: " + version + b"\n"
                status += b"\nPackage: other\nVersion: 0.2.0-4.1\nStatus: install ok installed\n"
                device.read.side_effect = [b"binary", info, status]
                self.assertEqual(update.installed(device, expected), result)
        device.read.side_effect = [None]
        self.assertFalse(update.installed(device, expected))
