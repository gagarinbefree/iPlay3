"""Build a small gzip-compressed Debian 2.0 package without Homebrew."""
import gzip
import io
from pathlib import Path
import sys
import tarfile

ICON_REFRESH = b'#!/bin/sh\nif [ "$1" = configure ]; then\n    exec /bin/su mobile -c /usr/bin/uicache\nfi\n'


def archive(entries):
    """Use fixed timestamps, root ownership and POSIX modes independent of the build host."""
    stream = io.BytesIO()
    with tarfile.open(fileobj=stream, mode="w", format=tarfile.USTAR_FORMAT) as tar:
        for name, payload in entries:
            info = tarfile.TarInfo("./" + name)
            if payload is None:
                info.type = tarfile.DIRTYPE
                info.mode = 0o755
                tar.addfile(info)
            else:
                info.mode = 0o755 if name in ("Applications/iPlay3.app/iPlay3", "postinst",
                                              "Applications/iPlay3.app/Frameworks/libsmb2.dylib") else 0o644
                info.size = len(payload)
                tar.addfile(info, io.BytesIO(payload))
    return gzip.compress(stream.getvalue(), mtime=0)


def deb(app, control):
    """Store the signed bundle unmodified in the three standard ar members."""
    root = "Applications/iPlay3.app"
    files = [("Applications", None), (root, None)]
    for path in sorted(app.rglob("*")):
        if path.is_symlink():
            raise ValueError("Unexpected link in bundle")
        name = root + "/" + path.relative_to(app).as_posix()
        files.append((name, None if path.is_dir() else path.read_bytes()))
    data = bytearray(b"!<arch>\n")
    metadata = archive([("control", control), ("postinst", ICON_REFRESH)])
    for name, blob in (("debian-binary", b"2.0\n"), ("control.tar.gz", metadata),
                       ("data.tar.gz", archive(files))):
        data.extend(f"{name:<16}{0:<12}{0:<6}{0:<6}{'100644':<8}{len(blob):<10}\x60\n".encode("ascii"))
        data.extend(blob)
        if len(blob) % 2:
            data.extend(b"\n")
    return bytes(data)


if __name__ == "__main__":
    bundle, metadata, target = map(Path, sys.argv[1:])
    target.write_bytes(deb(bundle, metadata.read_bytes()))
