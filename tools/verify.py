"""Check the signed iPad build and the two distribution containers."""
from pathlib import Path
import plistlib
import struct
import sys
import zipfile


def verify_binary(binary, kind=2):
    """Require a 32-bit ARMv7 Mach-O of the requested type targeting iOS 9.0."""
    if len(binary) < 28:
        raise ValueError("Truncated Mach-O header")
    magic, cpu, subtype, actual_kind, count, size, _ = struct.unpack_from("<7I", binary)
    if (magic, cpu, subtype & 0xffffff, actual_kind) != (0xfeedface, 12, 9, kind):
        raise ValueError("Unexpected ARMv7 Mach-O type")
    offset, end = 28, 28 + size
    versions = []
    if end > len(binary):
        raise ValueError("Truncated load commands")
    for _ in range(count):
        if offset + 8 > end:
            raise ValueError("Missing load command")
        cmd, length = struct.unpack_from("<II", binary, offset)
        if length < 8 or offset + length > end:
            raise ValueError("Invalid load command")
        if cmd == 0x25 and length >= 16:
            versions.append(struct.unpack_from("<I", binary, offset + 8)[0])
        offset += length
    if offset != end or versions != [0x090000]:
        raise ValueError("Expected iOS 9 deployment target")


def verify(folder):
    """Check package identity, launch artwork and byte equality of both app bundles."""
    sys.path.insert(0, str(Path(__file__).resolve().parent / "ipad"))
    import update
    files = update.contents((folder / (update.ARTIFACT + ".deb")).read_bytes())
    info = plistlib.loads(files[update.APP + "Info.plist"])
    if (info["MinimumOSVersion"], info["UIDeviceFamily"], info["CFBundleExecutable"]) != ("9.0", [2], "iPlay3"):
        raise ValueError("Unexpected iOS target")
    verify_binary(files[update.APP + "iPlay3"])
    verify_binary(files[update.APP + "Frameworks/libsmb2.dylib"], kind=6)
    if b"@executable_path/Frameworks/libsmb2.dylib" not in files[update.APP + "iPlay3"]:
        raise ValueError("Missing SMB dependency")
    if b"LESSER GENERAL PUBLIC LICENSE" not in files[update.APP + "libsmb2-license.txt"]:
        raise ValueError("Missing SMB license")
    if b"Xiph.Org Foundation" not in files[update.APP + "libFLAC-license.txt"]:
        raise ValueError("Missing FLAC license")
    for name, width, height in (("PlayIcon", 76, 76), ("PlayLaunch-Landscape", 1024, 768)):
        for scale, suffix in ((1, ""), (2, "@2x")):
            png = files[update.APP + name + suffix + ".png"]
            if png[:8] != b"\x89PNG\r\n\x1a\n" or struct.unpack(">II", png[16:24]) != (width*scale, height*scale):
                raise ValueError("Invalid artwork: " + name)
    with zipfile.ZipFile(folder / (update.ARTIFACT + ".ipa")) as ipa:
        expected = {k.replace("Applications/", "Payload/", 1): v for k, v in files.items()}
        if sorted(expected) != sorted(entry.filename for entry in ipa.infolist() if not entry.is_dir()):
            raise ValueError("Unexpected IPA layout")
        for name, data in expected.items():
            if ipa.read(name) != data:
                raise ValueError("Different IPA file: " + name)
    print("Verified iPlay3", info["CFBundleShortVersionString"], info["CFBundleVersion"], "ARMv7 iOS 9 DEB + IPA")


if __name__ == "__main__":
    verify(Path(sys.argv[1]))
