"""Grab the Quillex window from an X display as a PNG.

Scenic's own screenshot reads the GL front buffer, which Mesa's software
renderer under Xvfb leaves black. Reading the X server's framebuffer shows
exactly what is on the (virtual) screen instead.

usage: python3 xgrab.py DISPLAY OUT.png [window-title-substring]
"""
import struct
import sys
import zlib

from Xlib import X, display


def find_window(win, needle):
    try:
        name = win.get_wm_name()
    except Exception:
        name = None
    if isinstance(name, bytes):
        name = name.decode("utf-8", "replace")
    if name and needle in name:
        return win
    for child in win.query_tree().children:
        found = find_window(child, needle)
        if found is not None:
            return found
    return None


def main():
    disp, out = sys.argv[1], sys.argv[2]
    needle = sys.argv[3] if len(sys.argv) > 3 else "Quillex (test)"
    d = display.Display(disp)
    root = d.screen().root
    rg = root.get_geometry()
    x, y, w, h = 0, 0, rg.width, rg.height

    win = find_window(root, needle)
    if win is not None:
        g = win.get_geometry()
        origin = root.translate_coords(win, 0, 0)
        x, y = max(origin.x, 0), max(origin.y, 0)
        w, h = min(g.width, rg.width - x), min(g.height, rg.height - y)
    else:
        print("xgrab: no window titled *%s*; grabbing the whole screen" % needle, file=sys.stderr)

    raw = root.get_image(x, y, w, h, X.ZPixmap, 0xFFFFFFFF).data  # BGRX
    rows = bytearray()
    stride = w * 4
    for row in range(h):
        line = raw[row * stride:(row + 1) * stride]
        px = bytearray(w * 3)
        px[0::3] = line[2::4]
        px[1::3] = line[1::4]
        px[2::3] = line[0::4]
        rows.append(0)
        rows += px

    def chunk(tag, body):
        return struct.pack(">I", len(body)) + tag + body + struct.pack(">I", zlib.crc32(tag + body) & 0xFFFFFFFF)

    png = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(bytes(rows), 6))
        + chunk(b"IEND", b"")
    )
    with open(out, "wb") as f:
        f.write(png)
    print("%s %dx%d" % (out, w, h))


if __name__ == "__main__":
    main()
