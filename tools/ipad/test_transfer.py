"""Test package isolation before writes to the paired tablet."""
import unittest
from unittest.mock import Mock
import update


class TransferTests(unittest.TestCase):
    def test_invalid_package_is_never_staged(self):
        device = Mock()
        with self.assertRaises(ValueError):
            update.deploy(device, b"invalid")
        device.publish.assert_not_called()

    def test_dedicated_paths_and_no_unattended_installation(self):
        self.assertEqual(update.PACKAGE, "io.github.gagarinbefree.iplay3")
        self.assertEqual(update.APP, "Applications/iPlay3.app/")
        self.assertIn(update.APP + "check-44100.wav", update.APP_FILES)
        self.assertIn(update.APP + "Frameworks/libsmb2.dylib", update.APP_FILES)
        self.assertIn(update.APP + "libsmb2-license.txt", update.APP_FILES)
        self.assertIn(update.APP + "libFLAC-license.txt", update.APP_FILES)
        device = Mock()
        with unittest.mock.patch.object(update, "contents", return_value={"test": b"ok"}):
            device.read.return_value = None
            update.deploy(device, b"pkg")
            device.publish.assert_called_once_with("/var/root/iplay3-update.deb", b"pkg")
