"""Confirm that the USB preset contains only the selected SMB endpoint and login."""
import plistlib
import unittest
from unittest.mock import Mock

import preset


class PresetTests(unittest.TestCase):
    def setUp(self):
        self.settings = dict(host="nas.local", share="Музыка", smbPort=445, domain="HOME",
                             user="Guest", password="discard", folder="not the music root")

    def test_only_prefill_fields_are_copied(self):
        data = preset.prepare(self.settings)
        self.assertEqual(plistlib.loads(data), {"address": "smb://nas.local/Музыка", "login": "HOME\\Guest"})
        self.settings.update(smbPort=1445, user="", domain="")
        self.assertEqual(plistlib.loads(preset.prepare(self.settings)),
                         {"address": "smb://nas.local:1445/Музыка", "login": ""})

    def test_rejects_userinfo_and_path_traversal(self):
        for change in (dict(host="name@host"), dict(smbPort=0), dict(share="../bad"),
                       dict(share=""), dict(host="nas/share"), dict(share="..")):
            with self.subTest(change=change), self.assertRaises(ValueError):
                preset.prepare({**self.settings, **change})

    def test_no_overwrite_or_partial_transfer(self):
        device = Mock()
        device.read.return_value = b"unrelated"
        with self.assertRaises(ValueError):
            preset.install(device, self.settings)
        device.publish.assert_not_called()
        device.read.side_effect = [None, None, b"wrong"]
        with self.assertRaises(OSError):
            preset.install(device, self.settings)
        device.publish.assert_called_once_with("/var/mobile/Documents/iplay3-smb.plist",
                                                preset.prepare(self.settings))
