"""End-to-end red and green fixtures for the iPlay3 Infer launcher."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

INFER = Path(os.getenv("IPLAY3_INFER", r"D:\windows\Infer\infer.py"))


class InferIntegration(unittest.TestCase):
    def test_diagnostics_and_clean_build(self):
        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch)
            header = root / "audio.h"
            header.write_text("int read_sample(void);\n", encoding="ascii")
            source = root / "audio.c"
            objc = root / "Player.m"
            for broken in (True, False):
                with self.subTest(broken=broken):
                    body = "int *p = 0; return *p;" if broken else "return 42;"
                    source.write_text('#include "audio.h"\nint read_sample(void) { ' + body + ' }\n')
                    objc.write_text('__attribute__((objc_root_class))\n'
                                   '@interface Player\n- (int)value;\n@end\n'
                                   '@implementation Player\n- (int)value { ' + body + ' }\n@end\n')
                    result = subprocess.run([sys.executable, str(INFER), "audio.c", "Player.m", "audio.h"],
                                            cwd=root, capture_output=True, text=True, timeout=120)
                    self.assertEqual(result.returncode, 1 if broken else 0, result.stderr + result.stdout)
                    issues = json.loads((root / "infer-out/report.json").read_bytes())
                    if broken:
                        files = {Path(x["file"]).name for x in issues if x["bug_type"] == "NULLPTR_DEREFERENCE"}
                        self.assertEqual(files, {"audio.c", "Player.m"}, issues)
                    else:
                        self.assertEqual(issues, [])

    def test_ios_frameworks(self):
        with tempfile.TemporaryDirectory() as scratch:
            src = Path(scratch, "Route.m")
            src.write_text("#import <UIKit/UIKit.h>\n#import <AVFoundation/AVFoundation.h>\n"
                           "#if !defined(__arm__) || __IPHONE_OS_VERSION_MIN_REQUIRED != 90000\n"
                           "#error wrong target\n#endif\n"
                           "double currentRate(void) {return [[AVAudioSession sharedInstance] sampleRate];}\n")
            result = subprocess.run([sys.executable, str(INFER), "--ios", src.name], cwd=scratch,
                                    capture_output=True, timeout=90)
            self.assertEqual(result.returncode, 0, result.stderr[:1400])
            self.assertEqual(json.loads((src.parent / "infer-out/report.json").read_bytes()), [])

    def test_compile_failure(self):
        with tempfile.TemporaryDirectory() as scratch:
            src = Path(scratch, "bad.c")
            src.write_text("this is not valid C!\n")
            result = subprocess.run([sys.executable, str(INFER), src.name], cwd=scratch,
                                    capture_output=True, timeout=60)
            self.assertEqual(result.returncode, 2, result.stderr)
            self.assertIn(b"bad.c", result.stderr)
            self.assertFalse((src.parent / "infer-out/report.json").exists())


if __name__ == "__main__":
    unittest.main()
