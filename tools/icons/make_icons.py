"""Launcher icon candidates (62 x 62, black and white) with a radio theme.

  python -I tools/icons/make_icons.py [--out build/icons]

Each icon is drawn at 4x, reduced and thresholded to 1 bit (the Instinct 2X screen), and
must stay inside the round subwindow where the launcher shows it. Writes icon_<name>.png and
sheet.png (each candidate at 4x inside the circle, plus actual size).
"""
from __future__ import annotations

import argparse
import math
from pathlib import Path

from PIL import Image, ImageDraw

S = 62
K = 4          # supersampling
W = S * K
C = W // 2


def arcs(d: ImageDraw.ImageDraw, cx, cy, radii, start, end, width):
    for r in radii:
        d.arc([cx - r, cy - r, cx + r, cy + r], start, end, fill=255, width=width)


def tower(d):
    # lattice mast with radiating waves
    top, base = (C, 64), 214
    d.line([top, (C - 44, base)], fill=255, width=10)
    d.line([top, (C + 44, base)], fill=255, width=10)
    for i, y in enumerate(range(100, base, 30)):
        half = (y - top[1]) * 44 / (base - top[1])
        d.line([(C - half, y), (C + half, y)], fill=255, width=7)
        y2 = min(base, y + 30)
        half2 = (y2 - top[1]) * 44 / (base - top[1])
        if i % 2 == 0:
            d.line([(C - half, y), (C + half2, y2)], fill=255, width=5)
        else:
            d.line([(C + half, y), (C - half2, y2)], fill=255, width=5)
    d.ellipse([C - 11, 53, C + 11, 75], fill=255)
    arcs(d, C, 64, [34, 58], 200, 250, 9)
    arcs(d, C, 64, [34, 58], 290, 340, 9)


def handy(d):
    # handheld transceiver with antenna and waves
    x0, y0, x1, y1 = 74, 92, 150, 214
    d.rounded_rectangle([x0, y0, x1, y1], radius=14, fill=255)
    d.rounded_rectangle([x0 + 12, y0 + 14, x1 - 12, y0 + 50], radius=5, fill=0)      # display
    for i in range(4):                                                               # speaker
        yy = y0 + 66 + i * 12
        d.line([(x0 + 16, yy), (x1 - 16, yy)], fill=0, width=5)
    d.rounded_rectangle([x0 + 10, 40, x0 + 26, y0 + 4], radius=6, fill=255)          # antenna
    d.rectangle([x1 - 26, y0 - 14, x1 - 10, y0], fill=255)                            # knob
    arcs(d, x0 + 18, 52, [30, 52], 300, 30, 9)


def summit(d):
    # mountain with a whip antenna on the peak and waves (SOTA)
    peak = (110, 118)
    d.polygon([(26, 206), peak, (136, 146), (156, 126), (226, 206)], fill=255)
    d.line([(110, 122), (110, 70)], fill=255, width=8)
    d.ellipse([102, 60, 118, 76], fill=255)
    arcs(d, 110, 68, [28, 48], 205, 250, 9)
    arcs(d, 110, 68, [28, 48], 290, 335, 9)


def yagi(d):
    # Yagi antenna on a mast, pointing right, with waves ahead of it
    boom_y = 104
    d.line([(56, boom_y), (178, boom_y)], fill=255, width=9)
    for x, h in ((64, 44), (94, 38), (122, 33), (148, 29), (172, 25)):
        d.line([(x, boom_y - h), (x, boom_y + h)], fill=255, width=8)
    d.line([(94, boom_y), (94, 206)], fill=255, width=11)                               # mast
    d.line([(74, 206), (114, 206)], fill=255, width=9)
    arcs(d, 178, boom_y, [22, 40], 320, 40, 9)


DESIGNS = {"tower": tower, "handy": handy, "summit": summit, "yagi": yagi}


def render(fn) -> Image.Image:
    big = Image.new("L", (W, W), 0)
    fn(ImageDraw.Draw(big))
    small = big.resize((S, S), Image.LANCZOS)
    return small.point(lambda v: 255 if v >= 110 else 0).convert("1")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).resolve().parents[2] / "build" / "icons"))
    args = ap.parse_args()
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    cell = S * 4 + 40
    sheet = Image.new("RGB", (cell * len(DESIGNS), cell + 120), (235, 235, 235))
    d = ImageDraw.Draw(sheet)
    for i, (name, fn) in enumerate(DESIGNS.items()):
        icon = render(fn)
        icon.save(out / f"icon_{name}.png")
        # 4x inside a circle like the subwindow
        big = icon.convert("RGB").resize((S * 4, S * 4), Image.NEAREST)
        mask = Image.new("L", big.size, 0)
        ImageDraw.Draw(mask).ellipse([0, 0, S * 4 - 1, S * 4 - 1], fill=255)
        bg = Image.new("RGB", big.size, (60, 60, 60))
        bg.paste(big, (0, 0), mask)
        x = i * cell + 20
        sheet.paste(bg, (x, 20))
        d.ellipse([x - 4, 16, x + S * 4 + 3, 20 + S * 4 + 3], outline=(170, 190, 60), width=4)
        # actual size
        sheet.paste(icon.convert("RGB"), (x + S * 2 - S // 2, cell + 10))
        d.text((x + 10, cell + 85), f"{i + 1}: {name}", fill=(0, 0, 0))
    sheet.save(out / "sheet.png")
    print(out / "sheet.png")


if __name__ == "__main__":
    main()
