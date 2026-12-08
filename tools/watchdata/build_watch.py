"""Build the watch data (Connect IQ resources) from the municipality tables (tools/geodata/build_areas.py)
and the official SOTA and POTA lists.

  python -I tools/watchdata/build_watch.py [--tables build/tables] [--src sources] [--out data/watch]
  (tools/selfbuild/make_all.py runs this with the right arguments)

Output (not in Git; personal non-commercial use, see tools/geodata/notice.txt):
  <out>/resources/tiles.xml    per 1st mesh (PPUU = 1st mesh code) a string tPPUU =
                               "<L1:6><L2:6>" + muni_b64 + sota_b64 + pota_b64
  <out>/resources/tables.xml   <jsonData id="munis_N"> chunks of municipality text,
                               <jsonData id="sotaRegions"> SOTA association/region prefixes
  <out>/source/Tiles.mc        Tiles.tile(code), Tiles.muniChunk(n) -> resource ids (or null)
  <names>/resources/names.xml  (app only, the watch face has no names) per 2 x 2 block GGHH of 1st meshes
                               a jsonData string ngGGHH = per tile with points "\nPPUU|" + sota names
                               "^"-joined + "|" + pota names "^"-joined (record order); common pieces of
                               text replaced by one character each (U+0100 + i), jsonData string
                               nameTokens = the pieces, "|"-joined
  <names>/source/Names.mc      Names.block(code) -> resource id (or null)
  <out>/report.txt             sizes and counts

1st mesh: latitude band of 40' (p = floor(lat*1.5)), longitude band of 1 deg (u = floor(lon)-100).
Coordinates inside a tile: latq = floor((lat - p/1.5) * 1.5 * 65536), lonq = floor((lon - 100 - u) * 65536).

muni layer (version 2, little endian):
  u8 n, n x u16 municipality index (palette),
  8 x u16 start of group g (rows 10g..10g+9, south to north) in the group data (identical groups are stored once),
  group data: every group starts on a byte boundary; inside it bits are read MSB first, the end is padded with 0.
  Cell symbol: 0 = no municipality, 1 = no municipality and a boundary in the 1 km mesh,
  (v + 1) * 2 + b = palette entry v, b = boundary flag. sb = (2 * n + 1).bit_length() bits per symbol.
  A group codes its 10 rows from the south; an array a[80] (all 0 at the start of the group) holds the row below:
    bit 1 = the row equals a. bit 0 = commands until column c reaches 80 (L = Elias gamma, 1..80):
      0 COPY L: next L cells equal a.   10 LEFT L: next L cells = left cell (not at c = 0).
      110 NEXT L: s = a[j] for the first j > c with a[j] != a[c] (old values); next L cells = s.
      111 NEW sym(sb bits) L: next L cells = sym.
    The cells are rewritten in place, left to right (NEXT looks at old values right of c).
sota layer: records of 8 bytes: u16 latq, u16 lonq, u16 altitude m (12 bits) | points << 12,
  u16 number (10 bits) | region index << 10.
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


TOKEN0 = 0x100     # first token character (U+0100); the watch fonts never need these
MAX_TOKENS = 96


def make_tokens(texts: list[str], limit: int = MAX_TOKENS) -> tuple[list[str], list[str]]:
    """Replace common pieces of text (3 to 15 characters, no separators) by one character each,
    greedily by bytes saved. Deterministic: ties go to the smaller string. -> (tokens, new texts)."""
    import collections
    tokens: list[str] = []
    while len(tokens) < limit:
        c: collections.Counter[str] = collections.Counter()
        for t in texts:
            for n in range(3, 16):
                for i in range(len(t) - n + 1):
                    piece = t[i:i + n]
                    if "^" in piece or "|" in piece or max(piece) >= chr(TOKEN0):
                        continue
                    c[piece] += 1
        if not c:
            break
        # UTF-8: the token character is 2 bytes; the table pays the piece once plus a separator
        best = min(c, key=lambda k: (-((len(k) - 2) * c[k]), k))
        texts2 = [t.replace(best, chr(TOKEN0 + len(tokens))) for t in texts]
        gain = sum(len(a.encode()) - len(b.encode()) for a, b in zip(texts, texts2)) - len(best) - 1
        if gain <= 0:
            break
        tokens.append(best)
        texts = texts2
    return tokens, texts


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


def gamma(L: int) -> str:
    """Elias gamma code of L >= 1 as a bit string."""
    z = L.bit_length() - 1
    return "0" * z + format(L, "b")


def encode_row(new: list[int], a: list[int], sb: int) -> str:
    """Cheapest command list (dynamic programming) for one row; ties: COPY, LEFT, NEXT, NEW, then the
    smaller start column. a is the row below (south)."""
    if new == a:
        return "1"
    inf = 1 << 30
    cost = [inf] * 81
    back: list = [None] * 81
    cost[0] = 1                                   # the leading 0 bit
    for c in range(80):
        if cost[c] >= inf:
            continue
        opts = []
        k = 0
        while c + k < 80 and new[c + k] == a[c + k]:
            k += 1
        opts.append((0, "0", k, None))
        if c > 0:
            k = 0
            while c + k < 80 and new[c + k] == new[c - 1]:
                k += 1
            opts.append((1, "10", k, None))
        j = c + 1
        while j < 80 and a[j] == a[c]:
            j += 1
        if j < 80:
            sv = a[j]
            k = 0
            while c + k < 80 and new[c + k] == sv:
                k += 1
            opts.append((2, "110", k, None))
        k = 0
        while c + k < 80 and new[c + k] == new[c]:
            k += 1
        opts.append((3, "111" + format(new[c], "0%db" % sb), k, None))
        for kind, pre, kmax, _ in opts:
            for L in range(1, kmax + 1):
                bits = cost[c] + len(pre) + len(gamma(L))
                if bits < cost[c + L]:
                    cost[c + L] = bits
                    back[c + L] = (c, pre + gamma(L))
    out = []
    c = 80
    while c > 0:
        pc, code = back[c]
        out.append(code)
        c = pc
    return "0" + "".join(reversed(out))


def encode_muni(syms: list[list[int]], n: int) -> bytes:
    """syms[row][col] (80 x 80, symbols as in the module docstring) -> muni layer bytes (without palette)."""
    sb = (2 * n + 1).bit_length()
    groups: list[bytes] = []
    for g in range(8):
        a = [0] * 80
        bits = []
        for r in range(10):
            new = syms[g * 10 + r]
            bits.append(encode_row(new, a, sb))
            a = list(new)
        s = "".join(bits)
        s += "0" * (-len(s) % 8)
        groups.append(int(s, 2).to_bytes(len(s) // 8, "big") if s else b"")
    data, offs, seen = bytearray(), [], {}
    for gb in groups:
        if gb not in seen:
            seen[gb] = len(data)
            data += gb
        offs.append(seen[gb])
    assert all(o < 65536 for o in offs) and len(data) < 65536
    return b"".join(struct.pack("<H", o) for o in offs) + bytes(data)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tables", default=str(ROOT / "build" / "tables"),
                    help="folder with muni.bin and muniqt.bin (tools/geodata/build_areas.py)")
    ap.add_argument("--src", help="sources folder (tools/selfbuild/fetch_sources.py); jpost/ is read from it")
    ap.add_argument("--sota-csv", help="official SOTA summitslist.csv (instead of <tables>/sota.bin)")
    ap.add_argument("--pota-csv", help="official POTA all_parks_ext.csv (instead of <tables>/pota.bin)")
    ap.add_argument("--out", default=str(ROOT / "data" / "watch"))
    ap.add_argument("--names-out", help="names for the app (default: <out>names, e.g. data/watchnames)")
    args = ap.parse_args()
    tables, out = Path(args.tables), Path(args.out)
    nout = Path(args.names_out) if args.names_out else out.with_name(out.name + "names")
    for d in (out, nout):
        (d / "resources").mkdir(parents=True, exist_ok=True)
        (d / "source").mkdir(parents=True, exist_ok=True)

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
    symgrid = {}
    sota_rec = collections.defaultdict(list)
    pota_rec = collections.defaultdict(list)
    for m1, cells in grid.items():
        pal = sorted({mi for mi, _ in cells.values() if mi is not None})
        assert len(pal) < 255, (m1, len(pal))
        max_pal = max(max_pal, len(pal))
        pidx = {mi: i for i, mi in enumerate(pal)}
        syms = []
        for a in range(80):  # 3rd-mesh rows of the 1st mesh, south to north: q*10+r
            row = []
            for bcol in range(80):
                key = (a // 10 * 10 + bcol // 10) * 100 + (a % 10) * 10 + bcol % 10
                mi, bnd = cells.get(key, (None, False))
                row.append((0 if mi is None else (pidx[mi] + 1) * 2) + (1 if bnd else 0))
            syms.append(row)
        symgrid[m1] = syms
        head = struct.pack("<B", len(pal)) + b"".join(struct.pack("<H", mi) for mi in pal)
        tiles[m1][0] = head + encode_muni(syms, len(pal))

    today = datetime.date.today().strftime("%Y%m%d")
    sota = read_sota_csv(Path(args.sota_csv), today) if args.sota_csv else read_points(tables / "sota.bin")
    regions = sorted({ref.rsplit("-", 1)[0] for ref, *_ in sota})
    ridx = {r: i for i, r in enumerate(regions)}
    for ref, lat, lon, alt, ptsv, name in sota:
        m1 = mesh1(lat, lon)
        names[m1][0].append(name)
        la, lo = quant(lat, lon, m1)
        reg, num = ref.rsplit("-", 1)
        assert 0 <= alt < 4096 and 0 <= ptsv < 16 and 0 <= int(num) < 1024 and 0 <= ridx[reg] < 64, ref
        rec = (la, lo, alt | ptsv << 12, int(num) | ridx[reg] << 10)
        sota_rec[m1].append(rec)
        tiles[m1][1] += struct.pack("<HHHH", *rec)

    pota = read_pota_csv(Path(args.pota_csv)) if args.pota_csv else read_points(tables / "pota.bin")
    for ref, lat, lon, _, _, name in pota:
        m = re.fullmatch(r"JP-(\d{4})", ref)
        assert m, ref
        m1 = mesh1(lat, lon)
        names[m1][1].append(name)
        la, lo = quant(lat, lon, m1)
        pota_rec[m1].append((la, lo, int(m.group(1))))
        tiles[m1][2] += struct.pack("<HHH", la, lo, int(m.group(1)))

    # One string resource per tile, tPPUU = "<L1:6><L2:6>" + muni_b64 + sota_b64 + pota_b64 (L1, L2 = lengths of
    # the first two parts): the watch reads parts by offset (find() fails on string resources there) and
    # base64-decodes only the bytes it needs. Names (app only, in their own folder so the watch face does not
    # carry them) are one plain string per 2 x 2 block (a dictionary costs far more memory than a string; one
    # resource per tile would make the lookup switch, which is code and always in memory, 2.5 times longer).
    strs, raw = [], 0
    ntexts = {}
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
            ntexts[m1] = nm[0].replace(NL, "^") + "|" + nm[1].replace(NL, "^")
    # read everything back from the strings that are written (the reader is the Python model of the watch code)
    from watch_lookup import muni_grid, parse_tile   # noqa: E402 (watch_lookup imports this module)
    cells_checked = recs_checked = 0
    for line, m1 in zip(strs, sorted(tiles)):
        t = line[line.index(">") + 1:line.rindex("<")]
        mb, sb_, pb_ = parse_tile(t)
        if symgrid.get(m1):
            assert muni_grid(mb) == symgrid[m1], f"muni layer of tile {m1} differs"
            cells_checked += 80 * 80
        else:
            assert mb == b"", m1
        want = sota_rec[m1]
        assert len(sb_) == 8 * len(want), m1
        for i, rec in enumerate(want):
            assert struct.unpack_from("<HHHH", sb_, 8 * i) == rec, (m1, i)
        want = pota_rec[m1]
        assert len(pb_) == 6 * len(want), m1
        for i, rec in enumerate(want):
            assert struct.unpack_from("<HHH", pb_, 6 * i) == rec, (m1, i)
        recs_checked += len(sota_rec[m1]) + len(pota_rec[m1])
    (out / "resources" / "tiles.xml").write_text("<resources>\n    <strings>\n"
                                                 + "\n".join(strs) + "\n    </strings>\n</resources>\n",
                                                 encoding="utf-8")

    tcodes = sorted(ntexts)
    plain = sum(len(ntexts[c].encode()) for c in tcodes)
    # tokens only inside the names (never across the "\nPPUU|" heads the watch searches for)
    tokens, tpacked = make_tokens([ntexts[c] for c in tcodes])
    blocks: dict[int, str] = {}
    for c, v in zip(tcodes, tpacked):                    # the watch's expansion gives back the original
        x = "".join(tokens[ord(ch) - TOKEN0] if ord(ch) >= TOKEN0 else ch for ch in v)
        assert x == ntexts[c] and NL not in v, c
        blocks[group_key(c)] = blocks.get(group_key(c), "") + f"\n{c}|{v}"
    ncodes = sorted(blocks)
    packed = [blocks[c] for c in ncodes]
    nx = [f'    <jsonData id="ng{c}">{xml_escape(json.dumps(v))}</jsonData>' for c, v in zip(ncodes, packed)]
    nx.append(f'    <jsonData id="nameTokens">{xml_escape(json.dumps("|".join(tokens)))}</jsonData>')
    (nout / "resources" / "names.xml").write_text("<resources>\n" + "\n".join(nx) + "\n</resources>\n",
                                                  encoding="utf-8")
    nm_mc = ["import Toybox.Lang;", "", "// Generated by tools/watchdata/build_watch.py. Do not edit.",
             "module Names {", f"    const TOKEN0 = {TOKEN0};", "",
             "    // 1st mesh code (PPUU) -> names of its 2 x 2 block, or null",
             "    function block(code as Number) as ResourceId? {",
             "        switch ((code / 200) * 100 + (code % 100) / 2) {"]
    nm_mc += [f"            case {c}: return Rez.JsonData.ng{c};" for c in ncodes]
    nm_mc += ["        }", "        return null;", "    }", "}", ""]
    (nout / "source" / "Names.mc").write_text("\n".join(nm_mc), encoding="utf-8")

    # unit test vectors for the app (GeoData.pointName must give back the original names)
    t = ["import Toybox.Lang;", "import Toybox.Test;", "",
         "// Generated by tools/watchdata/build_watch.py. Do not edit.",
         "(:test)", "function namesMatchSource(logger as Test.Logger) as Boolean {", "    var ok = true;",
         "    var s;"]
    picks = []
    for k, c in enumerate(tcodes):
        for kind in (1, 2):
            lst = ntexts[c].split("|")[kind - 1].split("^")
            if lst == [""]:
                continue
            for idx in sorted({0, len(lst) - 1, (k * 7) % len(lst)}):
                picks.append((kind, c, idx, lst[idx]))
    picks = picks[::max(1, len(picks) // 60)]
    picks.append(max(picks + [(1, c, i, n) for c in tcodes for i, n in enumerate(ntexts[c].split("|")[0].split("^"))],
                     key=lambda q: (sum(1 for ch in q[3]), q[1])))
    for kind, c, idx, want in picks:
        assert '"' not in want and chr(92) not in want, want
        t += [f"    s = GeoData.pointName({kind}, {c}, {idx});",
              f'    if (!s.equals("{want}")) {{ logger.error("name {kind} {c} {idx}: " + s); ok = false; }}']
    t += ["    return ok;", "}", ""]
    (nout / "source" / "NamesTest.mc").write_text(NL.join(t), encoding="utf-8")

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
           "    function muniChunk(n as Number) as ResourceId? {", "        switch (n) {"]
    for n in range(nchunks):
        mc.append(f"            case {n}: return Rez.JsonData.munis_{n};")
    mc += ["        }", "        return null;", "    }", "}", ""]
    (out / "source" / "Tiles.mc").write_text("\n".join(mc), encoding="utf-8")

    rep = [f"tiles {len(codes)}, raw bytes {raw}, tile strings {sum(len(i) for i in strs)} characters",
           f"layer bytes: muni {sum(len(t[0]) for t in tiles.values())}, sota {sum(len(t[1]) for t in tiles.values())},"
           f" pota {sum(len(t[2]) for t in tiles.values())}; base64 characters: muni {sum(len(b64(bytes(t[0]))) for t in tiles.values())},"
           f" sota {sum(len(b64(bytes(t[1]))) for t in tiles.values())}, pota {sum(len(b64(bytes(t[2]))) for t in tiles.values())}",
           f"read back and equal: {cells_checked} muni cells ({cells_checked // 6400} tiles), {recs_checked} sota/pota records",
           f"municipalities {len(munis)} in {nchunks} chunks, max palette per tile {max_pal}",
           f"sota {len(sota)} points, {len(regions)} regions; pota {len(pota)} parks",
           f"largest tile raw {max(sum(len(x) for x in t) for t in tiles.values())} bytes",
           f"names: {len(ntexts)} tiles in {len(ncodes)} blocks, {plain} bytes -> {sum(len(v.encode()) for v in tpacked)} bytes"
           f" with {len(tokens)} tokens ({len('|'.join(tokens))} bytes)"]
    (out / "report.txt").write_text("\n".join(rep) + "\n", encoding="utf-8")
    print("\n".join(rep))


if __name__ == "__main__":
    main()
