"""Regression coverage for the iOS 9 bundle and the stereo line check."""
import io
from pathlib import Path
import plistlib
import struct
import unittest
import wave

import tone
import verify

ROOT = Path(__file__).resolve().parents[1]


class BundleTests(unittest.TestCase):
    def test_armv7_linker_metadata_includes_optimized_string_operations(self):
        # Apple clang folds strchr on a literal in IPParse into a call to memchr.
        script = (ROOT / "ios/build.sh").read_text()
        exports = next(line for line in script.splitlines() if "symbols: [" in line)
        for symbol in ("_memchr", "_memcmp", "_memcpy", "_memmove", "_memset",
                       "_strchr", "_strcmp", "_strncmp"):
            self.assertIn(symbol, exports.replace(",", " ").split())

    def test_ipad_identity_and_deployment(self):
        info = plistlib.loads((ROOT / "ios/Info.plist").read_bytes())
        self.assertEqual(info["CFBundleIdentifier"], "io.github.gagarinbefree.iplay3")
        self.assertEqual(info["CFBundleExecutable"], "iPlay3")
        self.assertEqual(info["CFBundleShortVersionString"], "0.3.1")
        self.assertEqual(info["UIDeviceFamily"], [2])
        self.assertEqual(info["MinimumOSVersion"], "9.0")
        self.assertEqual(set(info["UISupportedInterfaceOrientations"]),
                         {"UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"})
        self.assertIn("Package: " + info["CFBundleIdentifier"], (ROOT / "ios/control").read_text().splitlines())

    def test_macho_rejects_wrong_cpu_target_or_truncation(self):
        def executable(cpu=12, version=0x90000):
            return struct.pack("<11I", 0xfeedface, cpu, 9, 2, 1, 16, 0, 0x25, 16, version, 0xa0300)
        verify.verify_binary(executable())
        dylib = bytearray(executable())
        struct.pack_into("<I", dylib, 12, 6)
        verify.verify_binary(dylib, kind=6)
        with self.assertRaises(ValueError):
            verify.verify_binary(executable(), kind=6)
        for data in (executable(7), executable(version=0xa0000), executable()[:-1], b""):
            with self.assertRaises(ValueError):
                verify.verify_binary(data)

    def test_stereo_pulses_are_quiet_alternating_and_faded(self):
        for rate in (44100, 48000):
            with self.subTest(rate=rate), wave.open(io.BytesIO(tone.generate(rate))) as wav:
                self.assertEqual(wav.getparams()[:4], (2, 2, rate, rate * 2))
                for active in (0, 1):
                    samples = list(struct.iter_unpack("<hh", wav.readframes(rate)))
                    levels = [pair[active] for pair in samples]
                    self.assertTrue(all(pair[1-active] == 0 for pair in samples))
                    self.assertTrue(1400 <= max(map(abs, levels)) <= 1700)
                    self.assertEqual(levels[0], 0)
                    self.assertLess(max(map(abs, levels[:rate // 1000])), 100)
                    self.assertFalse(any(levels[-rate // 10:]))
                    crossings = sum(a <= 0 < b for a, b in zip(levels, levels[1:]))
                    self.assertAlmostEqual(crossings, 440 * .8, delta=1)
