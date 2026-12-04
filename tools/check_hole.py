"""Distance from lit pixels to the edge of the visible screen, for any device, in a simulator
capture (simshot PNG).

The visible screen ("hole") comes from the device's own art in the SDK device folder: the pixels of
device.png (or <device>.png) that are transparent inside the display box of simulator.json. The art
also covers the subwindow ring. The capture's screen origin is found by matching the device art
against the capture (the simulator window's frame and menu bar differ: a narrow window wraps the menu
onto two lines); usually the display location + (9, 52), on instincte40mm + (9, 71).

    python tools/check_hole.py <device> <capture.png> [...]

Prints the smallest distance (Chebyshev, in pixels: 1 = touching diagonally) and the closest spots.
"""
import json
import os
import sys

from PIL import Image

DEV = os.path.join(os.environ["APPDATA"], "Garmin", "ConnectIQ", "Devices")
FRAME = (9, 52)


def _art(device):
    d = os.path.join(DEV, device)
    art = os.path.join(d, "device.png")
    if not os.path.exists(art):
        art = os.path.join(d, device + ".png")
    return Image.open(art).convert("RGBA")


def frame(device, path):
    """(dx, dy) from the device art to the capture: the shift where opaque art pixels match best."""
    art = _art(device)
    apx = art.load()
    cap = Image.open(path).convert("RGB")
    cpx = cap.load()
    W, H = art.size
    pts = [(x, y) for y in range(0, H, 7) for x in range(0, W, 7) if apx[x, y][3] == 255]
    best = None
    for dy in range(30, 110):
        for dx in range(0, 20):
            s = 0
            for (x, y) in pts:
                if x + dx >= cap.size[0] or y + dy >= cap.size[1]:
                    s += 999
                    continue
                a, c = apx[x, y], cpx[x + dx, y + dy]
                s += abs(a[0] - c[0]) + abs(a[1] - c[1]) + abs(a[2] - c[2])
            if best is None or s < best[0]:
                best = (s, dx, dy)
    return best[1], best[2]


def hole(device, path=None):
    d = os.path.join(DEV, device)
    sim = json.load(open(os.path.join(d, "simulator.json"), encoding="utf-8"))
    loc = sim["display"]["location"]
    art = os.path.join(d, "device.png")
    if not os.path.exists(art):
        art = os.path.join(d, device + ".png")
    px = Image.open(art).convert("RGBA").load()
    w, h = loc["width"], loc["height"]
    vis = {(x, y) for y in range(h) for x in range(w) if px[loc["x"] + x, loc["y"] + y][3] < 128}
    fx, fy = frame(device, path) if path else FRAME
    return vis, (loc["x"] + fx, loc["y"] + fy), w, h


def check(device, path, show=6):
    vis, (ox, oy), w, h = hole(device, path)
    px = Image.open(path).convert("RGB").load()
    lit = [(x, y) for y in range(h) for x in range(w) if min(px[ox + x, oy + y]) >= 250]
    hidden = [(x, y) for (x, y) in lit if (x, y) not in vis]
    res = []
    for (x, y) in lit:
        r = 0
        while r < 12:
            ring = [(x + dx, y + dy) for dx in range(-r, r + 1) for dy in range(-r, r + 1)
                    if max(abs(dx), abs(dy)) == r]
            if any(q not in vis for q in ring):
                break
            r += 1
        res.append((r, x, y))
    res.sort()
    print(f"{os.path.basename(path)} origin {(ox, oy)}: lit {len(lit)}, under the art {len(hidden)}, closest {res[:show]}")
    return res


if __name__ == "__main__":
    for p in sys.argv[2:]:
        check(sys.argv[1], p)
