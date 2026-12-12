"""Check local changes or the exact snapshots selected by Git for a push."""
import os
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def verify(root):
    """Run all local regression tests first, then check Infer and iOS sources."""
    tests = sorted(root.rglob("test_*.py"))
    probe = root / "tools/test_infer.py"
    tests.remove(probe)
    if not tests:
        raise ValueError("No local tests found")

    def run(*args):
        subprocess.run([sys.executable, "-B", *args], cwd=root, check=True)

    print("[1/2] Local tests", flush=True)
    for test in tests:
        run("-m", "unittest", "discover", "-s", str(test.parent), "-p", test.name, "-v")

    # Git for Windows prepends its own ssh, which cannot use the Windows agent.
    if os.name == "nt":
        openssh = Path(os.environ["SystemRoot"]) / "System32/OpenSSH"
        if (openssh / "ssh.exe").is_file():
            os.environ["PATH"] = str(openssh) + os.pathsep + os.environ["PATH"]
    print("[2/2] Infer integration", flush=True)
    run(str(probe), "-v")
    files = sorted(p.relative_to(root).as_posix() for p in (root / "ios").rglob("*")
                   if p.is_file() and p.suffix in {".c", ".m", ".h"})
    if not any(f.endswith((".c", ".m")) for f in files):
        print("No iOS sources yet. Only the Infer integration was checked.", flush=True)
        return
    launcher = os.environ.get("IPLAY3_INFER", r"D:\windows\Infer\infer.py")
    print("Infer: project sources", flush=True)
    headers = sorted(p.relative_to(root).as_posix() for p in (root / "vendor/smb2").glob("*.h"))
    run(launcher, "--ios", "-I", "ios", "-I", "vendor", *files, *headers)


def push_tips(lines):
    """Git supplies one update per line. A deletion carries an all-zero local ID."""
    seen = set()
    for line in lines:
        _, revision, _, _ = line.split()
        if revision.strip("0") and revision not in seen:
            seen.add(revision)
            yield revision


def verify_commit(revision):
    """Isolate the pushed tree from uncommitted changes and generated files."""
    print(f"Checking {revision}", flush=True)
    with tempfile.TemporaryDirectory(prefix="iplay3-") as directory:
        archive = Path(directory) / "source.tar"
        snapshot = Path(directory) / "source"
        subprocess.run(["git", "archive", "--format=tar", "-o", str(archive), revision],
                       cwd=ROOT, check=True)
        with tarfile.open(archive) as tar:
            tar.extractall(snapshot, filter="data")
        verify(snapshot)


if __name__ == "__main__":
    try:
        if sys.argv[1:] == ["--pre-push"]:
            for tip in push_tips(sys.stdin):
                verify_commit(tip)
        elif len(sys.argv) == 1:
            verify(ROOT)
        else:
            raise ValueError("Usage: python -B tools/check.py [--pre-push]")
    except (OSError, ValueError, subprocess.CalledProcessError, tarfile.TarError) as error:
        print(f"Checks failed: {error}\nFix the issue and repeat from stage 1.", file=sys.stderr)
        sys.exit(1)
