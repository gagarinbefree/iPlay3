"""Validate and stage iPlay3 on one paired iPad through AFC2."""
import argparse
import io
import plistlib
from pathlib import Path
import subprocess
import sys
import tarfile



PACKAGE = "io.github.gagarinbefree.iplay3"
ARTIFACT = "iPlay3-armv7"
# Verify the bytes independently of the package builder. Legacy bundles have no script.
ALLOWED_POSTINST = b'#!/bin/sh\nif [ "$1" = configure ]; then\n    exec /bin/su mobile -c /usr/bin/uicache\nfi\n'
APP = "Applications/iPlay3.app/"
APP_FILES = {APP + name for name in (
    "iPlay3", "Info.plist", "_CodeSignature/CodeResources",
    "check-44100.wav", "check-48000.wav", "Record.png",
    "Frameworks/libsmb2.dylib", "libsmb2-license.txt", "libFLAC-license.txt"
)}
APP_FILES.update(APP + name + suffix + ".png"
                 for name in ("PlayIcon", "PlayLaunch-Landscape") for suffix in ("", "@2x"))


def contents(deb):
    """contents. Validates the Debian package layout, identifiers, ownership and permissions.

    :param deb: Complete Debian archive bytes.
    :return: Expected device file contents keyed by package-relative path.
    """
    if not deb.startswith(b"!<arch>\n") or len(deb) > 16 * 1024 * 1024:
        raise ValueError("Invalid Debian archive")
    members, offset = {}, 8
    while offset < len(deb):
        header = deb[offset:offset + 60]
        name = header[:16].decode().strip().rstrip("/")
        if header[58:] != b"`\n" or name in members:
            raise ValueError("Invalid ar member")
        length = int(header[48:58])
        offset += 60
        if length < 0 or offset + length > len(deb):
            raise ValueError("Invalid member length")
        members[name] = deb[offset:offset + length]
        offset += length + length % 2
    if set(members) != {"debian-binary", "control.tar.gz", "data.tar.gz"} or members["debian-binary"] != b"2.0\n":
        raise ValueError("Unexpected Debian archive layout")
    files = {}
    for part in ("control", "data"):
        with tarfile.open(fileobj=io.BytesIO(members[part + ".tar.gz"]), mode="r:gz") as tar:
            for entry in tar:
                name = entry.name.removeprefix("./").rstrip("/")
                if entry.uid or entry.gid or entry.mode & 0o7022:
                    raise ValueError("Unexpected owner or mode: " + name)
                if entry.isdir() and (name in ("", ".") or part == "data" and
                        name in ("Applications", APP[:-1], APP + "_CodeSignature", APP + "Frameworks")):
                    continue
                allowed = {"control", "postinst"} if part == "control" else APP_FILES
                if (name not in allowed or name in files or not entry.isfile()
                        or entry.size > 8 * 1024 * 1024):
                    raise ValueError("Unexpected package entry: " + name)
                if name in (APP + "iPlay3", APP + "Frameworks/libsmb2.dylib") and entry.mode != 0o755:
                    raise ValueError("Not executable")
                if name == "postinst" and (entry.mode != 0o755 or entry.size != len(ALLOWED_POSTINST)):
                    raise ValueError("Invalid postinst permissions or size")
                files[name] = tar.extractfile(entry).read()
                if name == "postinst" and files[name] != ALLOWED_POSTINST:
                    raise ValueError("Unexpected postinst contents")
    files.pop("postinst", None)
    if (b"Package: " + PACKAGE.encode()) not in files.pop("control").splitlines():
        raise ValueError("Wrong package identifier")
    if plistlib.loads(files[APP + "Info.plist"])["CFBundleIdentifier"] != PACKAGE:
        raise ValueError("Wrong app bundle identifier")
    if set(files) != APP_FILES:
        raise ValueError("Incomplete app")
    return files


def installed(device, expected):
    """installed. Checks installed file contents and the package manager's recorded state.

    :param device: Open USB session for the paired iPad.
    :param expected: Mapping of package-relative paths to their expected bytes.
    :return: True when all files match and dpkg reports a completed installation.
    """
    if not all(device.read("/" + name) == data for name, data in expected.items()):
        return False
    # Files may have been unpacked while dpkg is still configuring this build.
    info = plistlib.loads(expected[APP + "Info.plist"])
    version = f"{info['CFBundleShortVersionString']}-{info['CFBundleVersion']}"
    required = {b"Package: " + PACKAGE.encode(), b"Status: install ok installed",
                b"Version: " + version.encode()}
    status = device.read("/var/lib/dpkg/status") or b""
    return any(required.issubset(block.splitlines()) for block in status.split(b"\n\n"))


def deploy(device, deb):
    """Stage the checked package for a local dpkg install, or confirm all installed bytes."""
    expected = contents(deb)
    if installed(device, expected):
        return "installed and verified"
    device.publish("/var/root/iplay3-update.deb", deb)
    return "staged and read back; pending dpkg installation on iPad"


if __name__ == "__main__":
    from usb import Device
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("deb", type=Path)
    parser.add_argument("--suite", type=Path, default=Path("D:/windows/libimobile-suite-latest_w64"))
    args = parser.parse_args()
    ids = subprocess.check_output([args.suite / "idevice_id.exe", "-l"], text=True).split()
    if len(ids) != 1:
        sys.exit("Connect one paired iPad 3")
    model = subprocess.check_output([args.suite / "ideviceinfo.exe", "-u", ids[0], "-k", "ProductType"], text=True)
    if model.strip() not in ("iPad3,1", "iPad3,2", "iPad3,3"):
        sys.exit("Expected iPad 3")
    device = Device(args.suite, ids[0])
    try:
        print(deploy(device, args.deb.read_bytes()))
    finally:
        device.close()
