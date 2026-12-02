"""Build the watch data (Connect IQ resources) from the municipality tables (tools/geodata/build_areas.py)
and the official SOTA and POTA lists.

  python -I tools/watchdata/build_watch.py [--tables build/tables] [--src sources] [--out data/watch]
  (tools/selfbuild/make_all.py runs this with the right arguments)

Output (not in Git; personal non-commercial use, see tools/geodata/notice.txt):
  <out>/resources/tiles.xml    per 1st mesh (PPUU = 1st mesh code) a string tPPUU =
                               "<L1:6><L2:6>" + muni_b64 + sota_b64 + pota_b64; per 2 x 2 block GGHH a jsonData
                               ngGGHH = {"PPUU": [sota names, pota names]} (^-joined; app only)
  <out>/resources/tables.xml   <jsonData id="munis_N"> chunks of municipality text,
                               <jsonData id="sotaRegions"> SOTA association/region prefixes
  <out>/source/Tiles.mc        Tiles.tile(code), Tiles.names(code) -> resource ids (or null)
  <out>/report.txt             sizes and counts

1st mesh: latitude band of 40' (p = floor(lat*1.5)), longitude band of 1 deg (u = floor(lon)-100).
Coordinates inside a tile: latq = floor((lat - p/1.5) * 1.5 * 65536), lonq = floor((lon - 100 - u) * 65536).

muni layer (little endian):
  u8 n, n x u16 municipality index (palette),
  80 x u16 offset of each 3rd-mesh row (south to north) from the start of the run data,
  run data: per row, pairs (u8 value, u8 count) covering 80 columns (west to east);
  value = palette index, 0xFF = no municipality; count bits 0-6 = number of meshes (1..80),
  count bit 7 = these 1 km meshes contain a boundary.
sota layer: records of 10 bytes: u16 latq, u16 lonq, u8 region index, u8 points, u16 number, i16 altitude m.
pota layer: records of 6 bytes: u16 latq, u16 lonq, u16 number (JP-%04d).
munis_N: municipality index i is entry i % 64 of chunk i / 64; entries separated by "\n":
  "<kind><code>|<name>" with kind C = JCC (4 or 6 digits for wards), G = JCG (5 digits), - = none.
"""
from __future__ import annotations

import argparse
import datetime
import base64
import collections
import json
import math
import re
import struct
import sys
from xml.sax.saxutils import escape as xml_escape
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from study_muni import NODE, Tree, load  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
CHUNK = 64
NONE = 0xFF
NL = chr(10)


def cstr(b: bytes) -> str:
    return b.split(b"\0", 1)[0].decode("utf-8")


def read_header(b: bytes):
    n, rsize, roff, naux, aoff, nidx, ioff = struct.unpack_from("<IIIIIII", b, 12)
    return n, rsize, roff, naux, aoff


JPOST = Path(__file__).resolve().parents[2] / "sources" / "jpost" / "KEN_ALL_ROME.CSV"
SUFFIX = {"SHI": "", "KU": "-ku", "MACHI": "-machi", "CHOU": "-cho", "MURA": "-mura", "SON": "-son"}


# municipalities missing from the Japan Post file (Northern Territories, unassigned land, islands)
MANUAL = {
    "色丹村": "Shikotan-mura", "泊村": "Tomari-mura", "留夜別村": "Ruyobetsu-mura", "留別村": "Rubetsu-mura",
    "紗那村": "Shana-mura", "蘂取村": "Shibetoro-mura", "所属未定地": "Unassigned",
    "三宅村": "Miyake-mura", "八丈町": "Hachijo-machi", "須恵町": "Sue-machi",
}


def simple(word: str) -> str:
    """Japan Post romaji word -> plain Hepburn without long vowels: CHUUOU -> Chuo, OOITA -> Oita."""
    w = word.upper()
    for a, b in (("UU", "U"), ("OU", "O"), ("OO", "O")):
        w = w.replace(a, b)
    return w.capitalize()


def jpost_names(path: Path = JPOST) -> dict[str, str]:
    """Japanese 'gun+city+ward' (no spaces) -> display romaji of the municipality (gun dropped):
    'SAPPORO SHI CHUUOU KU' -> 'Sapporo Chuo-ku', '... GUN TANAGURA MACHI' -> 'Tanagura-machi'."""
    import csv
    out: dict[str, str] = {}
    if not path.exists():
        return out
    with path.open(encoding="cp932", newline="") as f:
        for row in csv.reader(f):
            key = row[2].replace("\u3000", "").replace(" ", "")
            if key in out:
                continue
            words = row[5].split()
            if "GUN" in words:
                words = words[words.index("GUN") + 1:]
            parts: list[str] = []
            for w in words:
                if w in SUFFIX and parts:
                    parts[-1] += SUFFIX[w]
                else:
                    parts.append(simple(w))
            out[key] = " ".join(parts)
    return out


def read_munis(path: Path, jpost: Path = JPOST):
    b = path.read_bytes()
    n, rsize, roff, _, _ = read_header(b)
    names = jpost_names(jpost)
    out = []
    for i in range(n):
        r = b[roff + i * rsize: roff + (i + 1) * rsize]
        code = struct.unpack_from("<I", r, 0)[0]
        jcc, ward, jcg = cstr(r[4:12]), cstr(r[12:20]), cstr(r[20:28])
        city_r, ward_r = cstr(r[204:224]), cstr(r[224:244])
        key = (cstr(r[44:68]) + cstr(r[68:104]) + cstr(r[104:128])).replace(" ", "").replace("\u3000", "")
        # Japan Post romaji (full length); then the few it lacks; the table's own 20-byte romaji last
        name = names.get(key) or MANUAL.get(cstr(r[68:104])) or f"{city_r} {ward_r}".strip()
        if ward:
            text = f"C{ward}|{name}"
        elif jcc:
            text = f"C{jcc}|{name}"
        elif jcg:
            text = f"G{jcg}|{name}"
        else:
            text = f"-|{name}"
        out.append((code, text.replace("\n", " ")))
    return out


def clean_name(name: str) -> str:
    """Watch-safe name: full-width forms to ASCII (NFKC), single spaces, no separator characters,
    anything still outside ASCII dropped (the watch's own fonts have no other glyphs)."""
    import unicodedata
    name = unicodedata.normalize("NFKC", name).replace("|", "/").replace("^", " ")
    name = " ".join(name.split())
    return name.encode("ascii", "ignore").decode("ascii")


def read_sota_csv(path: Path, today: str):
    """Official SOTA summitslist.csv -> points of the Japanese associations (JA, JA5, JA6, JA8, ...)
    that are valid today: (ref, lat, lon, altitude m, points, name)."""
    import csv
    pts = []
    with path.open(encoding="utf-8-sig", errors="replace", newline="") as f:
        f.readline()                                     # "SOTA Summits List (Date=...)"
        for r in csv.DictReader(f):
            ref = r["SummitCode"]
            if not ref.startswith("JA"):
                continue
            d0, d1 = r["ValidFrom"], r["ValidTo"]        # dd/mm/yyyy
            if (d0[6:] + d0[3:5] + d0[:2]) > today or (d1[6:] + d1[3:5] + d1[:2]) < today:
                continue
            pts.append((ref, float(r["Latitude"]), float(r["Longitude"]), int(float(r["AltM"] or 0)),
                        int(float(r["Points"] or 0)), clean_name(r["SummitName"])))
    return pts


def read_pota_csv(path: Path):
    """Official POTA all_parks_ext.csv -> active Japanese parks (JP-xxxx): (ref, lat, lon, 0, 0, name)."""
    import csv
    pts = []
    with path.open(encoding="utf-8-sig", errors="replace", newline="") as f:
        for r in csv.DictReader(f):
            ref = r["reference"]
            if not re.fullmatch(r"JP-\d{4}", ref) or r.get("active", "1") != "1":
                continue
            pts.append((ref, float(r["latitude"]), float(r["longitude"]), 0, 0,
                        clean_name(r["name"])))
    return pts


def read_points(path: Path):
    b = path.read_bytes()
    n, rsize, roff, _, sstart = read_header(b)  # aux = string store
    pts = []
    for i in range(n):
        r = b[roff + i * rsize: roff + (i + 1) * rsize]
        ref = cstr(r[0:16])
        lat, lon = struct.unpack_from("<ii", r, 20)
        alt, pts_ = struct.unpack_from("<hH", r, 28)
        flags = struct.unpack_from("<H", r, 38)[0]
        if flags & 1:  # expired
            continue
        eo, el = struct.unpack_from("<IH", r, 48)
        name = b[sstart + eo: sstart + eo + el].decode("ascii", "replace").replace("\n", " ").strip() if el else ""
        pts.append((ref, lat / 1e6, lon / 1e6, alt, pts_, name))
    return pts


def group_key(code: int) -> int:
    """2 x 2 block of 1st meshes: (p // 2) * 100 + u // 2 (the watch computes the same)."""
    return (code // 200) * 100 + (code % 100) // 2


def mesh1(lat: float, lon: float) -> int:
    return math.floor(lat * 1.5) * 100 + (math.floor(lon) - 100)


def quant(lat: float, lon: float, code: int):
    p, u = code // 100, code % 100
    latq = math.floor((lat - p / 1.5) * 1.5 * 65536)
    lonq = math.floor((lon - 100 - u) * 65536)
    assert 0 <= latq < 65536 and 0 <= lonq < 65536, (lat, lon, code)
    return latq, lonq


def b64(b: bytes) -> str:
    return base64.b64encode(b).decode("ascii")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tables", default=str(ROOT / "build" / "tables"),
                    help="folder with muni.bin and muniqt.bin (tools/geodata/build_areas.py)")
    ap.add_argument("--src", help="sources folder (tools/selfbuild/fetch_sources.py); jpost/ is read from it")
    ap.add_argument("--sota-csv", help="official SOTA summitslist.csv (instead of <tables>/sota.bin)")
    ap.add_argument("--pota-csv", help="official POTA all_parks_ext.csv (instead of <tables>/pota.bin)")
    ap.add_argument("--out", default=str(ROOT / "data" / "watch"))
    args = ap.parse_args()
    tables, out = Path(args.tables), Path(args.out)
    (out / "resources").mkdir(parents=True, exist_ok=True)
    (out / "source").mkdir(parents=True, exist_ok=True)

    jpost = Path(args.src) / "jpost" / "KEN_ALL_ROME.CSV" if args.src else JPOST
    munis = read_munis(tables / "muni.bin", jpost)
    midx = {code: i for i, (code, _) in enumerate(munis)}
    tree = Tree(*load(tables / "muniqt.bin"))

    # 3rd mesh -> (muni index or None, boundary) grouped by 1st mesh
    grid = collections.defaultdict(dict)
    for k, v in tree.recs.items():
        bnd = bool(v & NODE)
        m = tree.majority(v) if bnd else v
        grid[k // 10000][k % 10000] = (midx.get(m) if m else None, bnd)

    tiles = collections.defaultdict(lambda: [b"", bytearray(), bytearray()])
    names = collections.defaultdict(lambda: [[], []])
    max_pal = 0
    for m1, cells in grid.items():
        pal = sorted({mi for mi, _ in cells.values() if mi is not None})
        assert len(pal) < NONE, (m1, len(pal))
        max_pal = max(max_pal, len(pal))
        pidx = {mi: i for i, mi in enumerate(pal)}
        rows, offs = bytearray(), []
        for a in range(80):  # 3rd-mesh rows of the 1st mesh, south to north: q*10+r
            offs.append(len(rows))
            prev, cnt = None, 0
            for bcol in range(80):
                key = (a // 10 * 10 + bcol // 10) * 100 + (a % 10) * 10 + bcol % 10
                mi, bnd = cells.get(key, (None, False))
                val = (NONE if mi is None else pidx[mi], 0x80 if bnd else 0)
                if val == prev:
                    cnt += 1
                else:
                    if prev is not None:
                        rows += bytes((prev[0], prev[1] | cnt))
                    prev, cnt = val, 1
            rows += bytes((prev[0], prev[1] | cnt))
        head = struct.pack("<B", len(pal)) + b"".join(struct.pack("<H", mi) for mi in pal)
        head += b"".join(struct.pack("<H", o) for o in offs)
        tiles[m1][0] = head + bytes(rows)

    today = datetime.date.today().strftime("%Y%m%d")
    sota = read_sota_csv(Path(args.sota_csv), today) if args.sota_csv else read_points(tables / "sota.bin")
    regions = sorted({ref.rsplit("-", 1)[0] for ref, *_ in sota})
    ridx = {r: i for i, r in enumerate(regions)}
    for ref, lat, lon, alt, ptsv, name in sota:
        m1 = mesh1(lat, lon)
        names[m1][0].append(name)
        la, lo = quant(lat, lon, m1)
        reg, num = ref.rsplit("-", 1)
        tiles[m1][1] += struct.pack("<HHBBHh", la, lo, ridx[reg], min(ptsv, 255), int(num), alt)

    pota = read_pota_csv(Path(args.pota_csv)) if args.pota_csv else read_points(tables / "pota.bin")
    for ref, lat, lon, _, _, name in pota:
        m = re.fullmatch(r"JP-(\d{4})", ref)
        assert m, ref
        m1 = mesh1(lat, lon)
        names[m1][1].append(name)
        la, lo = quant(lat, lon, m1)
        tiles[m1][2] += struct.pack("<HHH", la, lo, int(m.group(1)))

    # One string resource per tile, tPPUU = "<L1:6><L2:6>" + muni_b64 + sota_b64 + pota_b64 (L1, L2 = lengths of
    # the first two parts): the watch reads parts by offset (find() fails on string resources there) and
    # base64-decodes only the bytes it needs. Names (app only) are jsonData shared by a 2 x 2 block of tiles,
    # ngGGHH = {"PPUU": [sota names, pota names]} (^-joined), GGHH = (p // 2) * 100 + u // 2.
    # Few resources and a small lookup table: the table is code, and code counts against the face's 60 KB.
    items, strs, raw = [], [], 0
    ngroups = {}
    for m1 in sorted(tiles):
        t = tiles[m1]
        raw += sum(len(x) for x in t)
        nm = ["\n".join(names[m1][0]), "\n".join(names[m1][1])]
        raw += sum(len(x) for x in nm)
        for nm_list in nm:
            assert "|" not in nm_list and "^" not in nm_list
        mb, sb, pb = b64(bytes(t[0])), b64(bytes(t[1])), b64(bytes(t[2]))
        strs.append(f'        <string id="t{m1}">{len(mb):06d}{len(sb):06d}{mb}{sb}{pb}</string>')
        if t[1] or t[2]:
            ngroups.setdefault(group_key(m1), {})[str(m1)] = [nm[0].replace(NL, "^"), nm[1].replace(NL, "^")]
    for gk in sorted(ngroups):
        items.append(f'    <jsonData id="ng{gk}">{xml_escape(json.dumps(ngroups[gk]))}</jsonData>')
    (out / "resources" / "tiles.xml").write_text("<resources>\n" + "\n".join(items) + "\n    <strings>\n"
                                                 + "\n".join(strs) + "\n    </strings>\n</resources>\n",
                                                 encoding="utf-8")

    tab = []
    for c in range(0, len(munis), CHUNK):
        s = "\n".join(t for _, t in munis[c:c + CHUNK])
        tab.append(f'    <jsonData id="munis_{c // CHUNK}">{xml_escape(json.dumps(s))}</jsonData>')
    tab.append(f'    <jsonData id="sotaRegions">{json.dumps("|".join(regions))}</jsonData>')
    (out / "resources" / "tables.xml").write_text("<resources>\n" + "\n".join(tab) + "\n</resources>\n",
                                                  encoding="utf-8")

    codes = sorted(tiles)
    nchunks = (len(munis) + CHUNK - 1) // CHUNK
    mc = ["import Toybox.Lang;", "", "// Generated by tools/watchdata/build_watch.py. Do not edit.",
          "module Tiles {", f"    const MUNI_CHUNK = {CHUNK};", "",
          "    // 1st mesh code (PPUU) -> tile string resource, or null",
          "    function tile(code as Number) as ResourceId? {", "        switch (code) {"]
    for c in codes:
        mc.append(f"            case {c}: return Rez.Strings.t{c};")
    mc += ["        }", "        return null;", "    }", "",
           "    // 1st mesh code -> names of its 2 x 2 block (jsonData {\"PPUU\": [sota, pota]}), or null",
           "    function names(code as Number) as ResourceId? {",
           "        switch ((code / 200) * 100 + (code % 100) / 2) {"]
    for gk in sorted(ngroups):
        mc.append(f"            case {gk}: return Rez.JsonData.ng{gk};")
    mc += ["        }", "        return null;", "    }", "",
           "    function muniChunk(n as Number) as ResourceId? {", "        switch (n) {"]
    for n in range(nchunks):
        mc.append(f"            case {n}: return Rez.JsonData.munis_{n};")
    mc += ["        }", "        return null;", "    }", "}", ""]
    (out / "source" / "Tiles.mc").write_text("\n".join(mc), encoding="utf-8")

    rep = [f"tiles {len(codes)}, raw bytes {raw}, base64 {sum(len(i) for i in items)}",
           f"municipalities {len(munis)} in {nchunks} chunks, max palette per tile {max_pal}",
           f"sota {len(sota)} points, {len(regions)} regions; pota {len(pota)} parks",
           f"largest tile raw {max(sum(len(x) for x in t) for t in tiles.values())} bytes"]
    (out / "report.txt").write_text("\n".join(rep) + "\n", encoding="utf-8")
    print("\n".join(rep))


if __name__ == "__main__":
    main()
