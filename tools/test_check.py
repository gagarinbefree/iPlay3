"""Regression tests for the local pre-push check order."""
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import check


class LocalChecks(unittest.TestCase):
    def setUp(self):
        self.enterContext(patch("check.print"))
        self.enterContext(patch.dict("os.environ"))
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        (self.root / "tools").mkdir()
        (self.root / "tools/test_example.py").touch()
        (self.root / "tools/test_infer.py").touch()
        (self.root / "ios").mkdir()
        for name in ("Play.m", "Buffer.c", "Buffer.h"):
            (self.root / "ios" / name).touch()

    @patch("check.subprocess.run")
    def test_failed_test_stops_before_infer(self, run):
        run.side_effect = subprocess.CalledProcessError(1, "tests")
        with self.assertRaises(subprocess.CalledProcessError):
            check.verify(self.root)
        self.assertEqual(run.call_count, 1)
        self.assertIn("test_example.py", str(run.call_args.args))
        self.assertTrue(run.call_args.kwargs["check"])

    @patch("check.subprocess.run")
    def test_repeat_both_stages_after_finding_or_analysis_failure(self, run):
        for status in (1, 2):
            with self.subTest(status=status):
                run.reset_mock()
                run.side_effect = [None, None, subprocess.CalledProcessError(status, "infer")]
                with self.assertRaises(subprocess.CalledProcessError):
                    check.verify(self.root)
                run.side_effect = None
                check.verify(self.root)
                self.assertEqual(run.call_count, 6)
                for offset in (0, 3):
                    tests, probe, scan = run.call_args_list[offset:offset+3]
                    self.assertIn("test_example.py", str(tests.args))
                    self.assertIn("test_infer.py", str(probe.args))
                    self.assertIn("--ios", scan.args[0])
                    for file in ("ios/Buffer.c", "ios/Buffer.h", "ios/Play.m"):
                        self.assertIn(file, scan.args[0])
                    self.assertTrue(all(c.kwargs["check"] for c in (tests, probe, scan)))

    @patch("check.subprocess.run")
    def test_infer_probe_runs_even_before_first_ios_source(self, run):
        (self.root / "ios").rename(self.root / "unused")
        check.verify(self.root)
        self.assertEqual(run.call_count, 2)
        self.assertIn("test_infer.py", str(run.call_args.args))

    def test_push_checks_each_distinct_tip_but_skips_deletions(self):
        a, b, zero = "a" * 40, "b" * 40, "0" * 40
        lines = [f"refs/heads/a {a} refs/heads/a {zero}",
                 f"refs/heads/b {b} refs/heads/b {a}",
                 f"refs/heads/c {a} refs/heads/c {zero}",
                 f"(delete) {zero} refs/heads/x {b}"]
        self.assertEqual(list(check.push_tips(lines)), [a, b])


if __name__ == "__main__":
    unittest.main()
