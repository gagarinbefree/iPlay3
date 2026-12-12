"""Compile just the pinned libFLAC decoder, both for tests and the ARMv7 player."""
from pathlib import Path
import hashlib
import os
import subprocess
import sys
import tempfile

PIN = "1507800de4b70e21be71f38caa0d9079d0bc6e45"
ROOT = Path(__file__).resolve().parents[1]
DEFAULT = Path("D:/windows/Infer/flac-" + PIN) if os.name == "nt" else ROOT / "flac-source"
SRC = Path(os.environ.get("IPLAY3_FLAC", DEFAULT)).resolve()
MODULES = "bitmath bitreader cpu crc fixed float format lpc md5 memory stream_decoder".split()


def verify():
    """Require the same C sources, headers and license on all build hosts."""
    digest = hashlib.sha256()
    files = [SRC / "COPYING.Xiph"]
    for directory in ("include", "src/libFLAC", "src/share"):
        files.extend(p for p in (SRC / directory).rglob("*") if p.suffix in (".h", ".c") and p.is_file())
    for path in sorted(files, key=lambda p: p.relative_to(SRC).as_posix()):
        digest.update(path.relative_to(SRC).as_posix().encode() + b"\0" + path.read_bytes().replace(b"\r\n", b"\n"))
    if digest.hexdigest() != "f7efa4d4bba7fd1a3f52b5b997cc3b0f9c1c2545ab02ff4262368d4f3af3ace5":
        raise ValueError("Wrong libFLAC source tree: " + str(SRC) + " " + digest.hexdigest())
    for header in (ROOT / "vendor/FLAC").glob("*.h"):
        if [s.rstrip() for s in header.read_bytes().splitlines()] != [
                s.rstrip() for s in (SRC / "include/FLAC" / header.name).read_bytes().splitlines()]:
            raise ValueError("Different libFLAC header: " + header.name)


def objects(out, sdk=None):
    verify()
    lib = SRC / "src/libFLAC"
    cc = ["clang"] if not sdk else ["xcrun", "clang", "-target", "armv7-apple-ios9.0", "-isysroot", sdk]
    flags = ["-O2", "-std=gnu11", "-DFLAC__NO_ASM", "-DFLAC__INTEGER_ONLY_LIBRARY",
             "-DFLAC__NO_DLL", "-DFLAC__HAS_OGG=0", "-DHAVE_BSWAP32", "-DHAVE_BSWAP16",
             "-DHAVE_INTTYPES_H", "-DNDEBUG", '-DPACKAGE_VERSION="1.5.0"',
             "-I", str(SRC / "include"), "-I", str(lib / "include")]
    sources = [str(lib / (name + ".c")) for name in MODULES]
    if os.name == "nt":
        sources.append(str(SRC / "src/share/win_utf8_io/win_utf8_io.c"))
        flags.extend(["-D_CRT_SECURE_NO_WARNINGS", "-D_CRT_NONSTDC_NO_DEPRECATE"])
    else:
        flags.append("-DHAVE_FSEEKO")
    subprocess.run([*cc, *flags, "-c", *sources], cwd=out, check=True)
    return [str(out / (Path(s).stem + ".o")) for s in sources]


if __name__ == "__main__":
    mode, dest = sys.argv[1:3]
    if mode == "test":
        with tempfile.TemporaryDirectory() as temp:
            objs = objects(Path(temp))
            apple = ["ios/Convert.c", "-framework", "AudioToolbox"] if sys.platform == "darwin" else []
            subprocess.run(["clang", "-Wall", "-Wextra", "-Werror", "-std=c11", "-DFLAC__NO_DLL",
                            "-Iios", "-Ivendor", "tools/playback_tests.c", "ios/Decode.c", "ios/Playback.c",
                            *apple, *objs, *(["-lshell32"] if os.name == "nt" else ["-lm"]), "-o", dest],
                           cwd=ROOT, check=True)
    elif mode == "objects":
        objects(Path(dest), *sys.argv[3:])
    else:
        raise ValueError(mode)
