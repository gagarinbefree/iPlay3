"""Render the record, app icon and iPad launch screens using only Python's standard library."""
from math import atan2, cos, hypot, sin
from pathlib import Path
import struct
import sys
import zlib


def png(path, size, rows, alpha=False):
    """Write non-interlaced RGB or RGBA rows."""
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    header = struct.pack(">IIBBBBB", *size, 8, 6 if alpha else 2, 0, 0, 0)
    raw = b"".join(b"\0" + row for row in rows)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
                     + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


def pixel(x, y, icon):
    """Shade the pressed grooves, specular bands and amber label in normalized coordinates."""
    r = hypot(x, y)
    if r >= 1:
        return (17, 21, 26) if icon else (0, 0, 0, 0)
    if r < (.48 if icon else .32):
        k = .88 + .12 * (1-y)
        rgb = (int(min(255, 249*k)), int(166*k), int(54*k))
        if icon:
            if -.155 < x < .285 and abs(y) < (.285-x)*.615:
                rgb = (25, 25, 25)
        elif r < .020 or .287 < r < .291 or .057 < r < .060:
            rgb = (43, 37, 29)
        elif .105 < abs(y) < .195 and abs(x) < .195:
            h = abs(y) - .105
            if h < .015 + .07 * (1 + cos(x*77)) * (1+sin(x*24)) / 4 and int((x+.2)*100) % 2:
                rgb = (69, 46, 16)
    else:
        angle = atan2(y, x)
        light = .36 + .55 * cos(angle - .90)**14 + .09 * cos(angle + .6)**8
        value = 9 + (48 + 8*sin(r*760) + 3*cos(r*229)) * light
        if any(abs(r-v) < .008 for v in (.365, .535, .707, .884, .968)):
            value *= .56
        if r > .985:
            value = 110 * light
        c = int(value)
        rgb = (c, c+3, c+6)
    return rgb if icon else rgb + (255,)


def rows(size, icon):
    """Build one square asset, supersampling the smaller Home Screen icons."""
    samples = 4 if icon else 1
    scale = (2.18 if icon else 2.01) / size
    for y in range(size):
        row = bytearray()
        for x in range(size):
            pixels = [pixel((x+(i+.5)/samples-size/2)*scale, (y+(j+.5)/samples-size/2)*scale, icon)
                      for i in range(samples) for j in range(samples)]
            row.extend(sum(channel) // len(channel) for channel in zip(*pixels))
        yield bytes(row)


def render(folder):
    """Generate precisely the iPad resources declared in Info.plist."""
    png(folder / "Record.png", (900, 900), rows(900, False), True)
    for scale, suffix in ((1, ""), (2, "@2x")):
        side = 76 * scale
        icon = list(rows(side, True))
        png(folder / f"PlayIcon{suffix}.png", (side, side), icon)
        width, height = 1024*scale, 768*scale
        bg = bytes((17, 21, 26))
        blank = [bg*width] * ((height-side)//2)
        pad = bg*((width-side)//2)
        png(folder / f"PlayLaunch-Landscape{suffix}.png", (width, height),
            blank + [pad + row + pad for row in icon] + blank)


if __name__ == "__main__":
    render(Path(sys.argv[1]))
