"""Bitmap font (BMFont text format) with only the kanji of the 47 prefecture names, so the watch
can show 北海道, 東京, ... whatever its language setting (its own fonts have no kanji in English).

  python tools/fonts/make_pref_font.py [--font C:/Windows/Fonts/NotoSansJP-VF.ttf] [--size 16]

Source font: Noto Sans JP (SIL Open Font License 1.1), weight Regular (the names are not bold;
only the prefecture digits of a JCC/JCG code are). Output, committed:
  common/resources/fonts/pref.fnt, pref.png, fonts.xml (OFL-NotoSansJP.txt beside them is the licence)
The glyphs are thresholded to 1 bit (the Instinct 2X screen).
"""
from __future__ import annotations

import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "common" / "resources" / "fonts"

# JARL prefecture numbers 01..47 (the first two digits of a JCC/JCG code), as shown on the watch
PREFS = ["北海道", "青森", "岩手", "秋田", "山形", "宮城", "福島", "新潟", "長野", "東京", "神奈川", "千葉",
         "埼玉", "茨城", "栃木", "群馬", "山梨", "静岡", "岐阜", "愛知", "三重", "京都", "滋賀", "奈良",
         "大阪", "和歌山", "兵庫", "富山", "福井", "石川", "岡山", "島根", "山口", "鳥取", "広島", "香川",
         "徳島", "愛媛", "高知", "福岡", "佐賀", "長崎", "熊本", "大分", "宮崎", "鹿児島", "沖縄"]
EXTRA = "都道府県"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--font", default="C:/Windows/Fonts/NotoSansJP-VF.ttf")
    ap.add_argument("--size", type=int, default=16)
    args = ap.parse_args()
    assert len(PREFS) == 47
    chars = sorted(set("".join(PREFS) + EXTRA))
    size = args.size
    font = ImageFont.truetype(args.font, size * 4)
    try:
        font.set_variation_by_name("Regular")
    except Exception:
        pass

    cols = 16
    rows = (len(chars) + cols - 1) // cols
    cell = size
    atlas = Image.new("RGBA", (cols * cell, rows * cell), (0, 0, 0, 0))
    lines = []
    for i, ch in enumerate(chars):
        big = Image.new("L", (cell * 4, cell * 4), 0)
        d = ImageDraw.Draw(big)
        # centre the glyph in the cell using its ink box
        l, t, r, b = d.textbbox((0, 0), ch, font=font)
        d.text(((cell * 4 - (r - l)) / 2 - l, (cell * 4 - (b - t)) / 2 - t), ch, fill=255, font=font)
        small = big.resize((cell, cell), Image.LANCZOS).point(lambda v: 255 if v >= 90 else 0)
        glyph = Image.new("RGBA", (cell, cell), (0, 0, 0, 0))
        glyph.putalpha(small)
        white = Image.new("RGBA", (cell, cell), (255, 255, 255, 255))
        x, y = (i % cols) * cell, (i // cols) * cell
        atlas.paste(white, (x, y), small)
        lines.append(f"char id={ord(ch)} x={x} y={y} width={cell} height={cell} xoffset=0 yoffset=0 "
                     f"xadvance={cell + 1} page=0 chnl=15")
    OUT.mkdir(parents=True, exist_ok=True)
    atlas.save(OUT / "pref.png")
    head = [f'info face="pref" size={size} bold=0 italic=0 charset="" unicode=1 stretchH=100 smooth=0 aa=1 '
            f'padding=0,0,0,0 spacing=0,0',
            f"common lineHeight={size + 1} base={size - 2} scaleW={atlas.width} scaleH={atlas.height} pages=1 packed=0",
            'page id=0 file="pref.png"',
            f"chars count={len(chars)}"]
    (OUT / "pref.fnt").write_text("\n".join(head + lines) + "\n", encoding="utf-8")
    (OUT / "fonts.xml").write_text('<fonts>\n    <font id="pref" filename="pref.fnt" antialias="false"/>\n</fonts>\n',
                                   encoding="utf-8")
    # OFL-NotoSansJP.txt (the licence that must travel with the font) is kept in the repository
    print(f"{len(chars)} glyphs, atlas {atlas.width}x{atlas.height} -> {OUT}")


if __name__ == "__main__":
    main()
