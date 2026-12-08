"""Reference lookups on the generated watch data (the same steps as common/source/GeoData.mc),
checked against the full municipality tables and the official SOTA/POTA lists, and test vectors for the Monkey C unit test.

  python -I tools/watchdata/watch_lookup.py [--n 3000]

Writes <data>/source/DataTest.mc with (:test) vectors and prints the agreement.
"""
from __future__ import annotations

import argparse
import html
import base64
import json
import math
import random
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_watch import read_munis, read_points, read_pota_csv, read_sota_csv  # noqa: E402
from study_muni import Tree, load, mesh_origin  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
R = 6371008.8
NEAR_VECTORS = 100       # land positions per kind (SOTA, POTA) in the generated test
TILES_PER_TEST = 4       # tiles checked by one generated test function (a long test is stopped by the simulator)


def parse_tile(t: str):
    """tile string "<L1:6><L2:6>" + three base64 parts -> [muni bytes, sota bytes, pota bytes]"""
    l1, l2 = int(t[0:6]), int(t[6:12])
    parts = [t[12:12 + l1], t[12 + l1:12 + l1 + l2], t[12 + l1 + l2:]]
    return [base64.b64decode(x) for x in parts]


class Bits:
    """MSB-first bit reader (the watch does the same with a byte position and a bit position)."""

    def __init__(self, b: bytes, byte: int):
        self.b, self.p = b, byte * 8

    def get(self, n: int) -> int:
        v = 0
        for _ in range(n):
            v = (v << 1) | ((self.b[self.p >> 3] >> (7 - (self.p & 7))) & 1)
            self.p += 1
        return v

    def gamma(self) -> int:
        z = 0
        while self.get(1) == 0:
            z += 1
        return (1 << z) | self.get(z)


def muni_group_rows(m: bytes, g: int, upto: int):
    """Decode the rows 10g .. 10g + upto of group g (version 2 muni layer); yields each row (list of 80 symbols).
    The same steps as GeoData.muniAt."""
    n = m[0]
    sb = (2 * n + 1).bit_length()
    base = 1 + 2 * n + 16
    r = Bits(m, base + int.from_bytes(m[1 + 2 * n + 2 * g: 3 + 2 * n + 2 * g], "little"))
    a = [0] * 80
    for _ in range(upto + 1):
        if r.get(1) == 0:
            c = 0
            while c < 80:
                if r.get(1) == 0:                                  # COPY
                    c += r.gamma()
                elif r.get(1) == 0:                                # LEFT
                    L = r.gamma()
                    for i in range(c, c + L):
                        a[i] = a[c - 1]
                    c += L
                elif r.get(1) == 0:                                # NEXT
                    L = r.gamma()
                    j = c + 1
                    while a[j] == a[c]:
                        j += 1
                    s = a[j]
                    for i in range(c, c + L):
                        a[i] = s
                    c += L
                else:                                              # NEW
                    sym = r.get(sb)
                    L = r.gamma()
                    for i in range(c, c + L):
                        a[i] = sym
                    c += L
            assert c == 80
        yield list(a)


def muni_grid(m: bytes):
    """All 80 rows (south to north) of symbols of a muni layer."""
    rows = []
    for g in range(8):
        rows += list(muni_group_rows(m, g, 9))
    return rows


class Watch:
    def __init__(self, data: Path):
        xml = (data / "resources" / "tiles.xml").read_text(encoding="utf-8")
        self.tiles = {}
        for m in re.finditer(r'<string id="t(\d+)">(.*?)</string>', xml):
            self.tiles[int(m.group(1))] = parse_tile(m.group(2))
        tab = (data / "resources" / "tables.xml").read_text(encoding="utf-8")
        self.regions = json.loads(re.search(r'id="sotaRegions">(.*?)</jsonData>', tab).group(1)).split("|")

    @staticmethod
    def code(lat, lon):
        return math.floor(lat * 1.5) * 100 + math.floor(lon) - 100

    def muni(self, lat, lon):
        c = self.code(lat, lon)
        t = self.tiles.get(c)
        if not t or not t[0]:
            return -1, False
        m = t[0]
        p, u = c // 100, c % 100
        row = math.floor(lat * 120) - p * 80
        col = math.floor((lon - 100) * 80) - u * 80
        n = m[0]
        rows = None
        for rows in muni_group_rows(m, row // 10, row % 10):
            pass
        sym = rows[col]
        if sym < 2:
            return -1, False
        v = sym // 2 - 1
        return int.from_bytes(m[1 + 2 * v: 3 + 2 * v], "little"), bool(sym & 1)

    def nearest(self, kind, lat, lon):
        size = 8 if kind == 1 else 6
        best = None
        for c, t in self.tiles.items():
            b = t[kind]
            p, u = c // 100, c % 100
            for o in range(0, len(b), size):
                plat = (p + (int.from_bytes(b[o:o + 2], "little") + 0.5) / 65536) / 1.5
                plon = 100 + u + (int.from_bytes(b[o + 2:o + 4], "little") + 0.5) / 65536
                d = dist(lat, lon, plat, plon)
                if best is None or d < best[0]:
                    if kind == 1:
                        w3 = int.from_bytes(b[o + 6:o + 8], "little")
                        label = f"{self.regions[w3 >> 10]}-{w3 & 0x3FF:03d}"
                    else:
                        label = f"JP-{int.from_bytes(b[o + 4:o + 6], 'little'):04d}"
                    best = (d, label)
        return best


def dist(lat1, lon1, lat2, lon2):
    f1, f2 = math.radians(lat1), math.radians(lat2)
    a = math.sin((f2 - f1) / 2) ** 2 + math.cos(f1) * math.cos(f2) * math.sin(math.radians(lon2 - lon1) / 2) ** 2
    return 2 * R * math.atan2(math.sqrt(min(1, a)), math.sqrt(max(0, 1 - a)))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tables", default=str(ROOT / "build" / "tables"))
    ap.add_argument("--src", default=str(ROOT / "sources"),
                    help="sources folder: the official SOTA/POTA lists are the reference (else <tables>/*.bin)")
    ap.add_argument("--data", default=str(ROOT / "data" / "watch"))
    ap.add_argument("--n", type=int, default=3000)
    args = ap.parse_args()
    data, tables = Path(args.data), Path(args.tables)
    w = Watch(data)
    munis = read_munis(tables / "muni.bin", Path(args.src) / "jpost" / "KEN_ALL_ROME.CSV")
    midx = {code: i for i, (code, _) in enumerate(munis)}
    tree = Tree(*load(tables / "muniqt.bin"))
    src = Path(args.src)
    if (src / "sota" / "summitslist.csv").exists():
        import datetime
        sota = read_sota_csv(src / "sota" / "summitslist.csv", datetime.date.today().strftime("%Y%m%d"))
        pota = read_pota_csv(src / "pota" / "all_parks_ext.csv")
    else:
        sota = read_points(tables / "sota.bin")
        pota = read_points(tables / "pota.bin")

    rnd = random.Random(7)
    keys = list(tree.recs)
    same = bnd_flag = total = 0
    vecs = []
    while total < args.n:
        k = rnd.choice(keys)
        la, lo = mesh_origin(k)
        lat, lon = la + rnd.random() / 120, lo + rnd.random() / 80
        truth = tree.lookup(lat, lon)
        if not truth:
            continue
        total += 1
        got, bnd = w.muni(lat, lon)
        ok = got == midx.get(truth)
        same += ok
        bnd_flag += (not ok) and bnd
        if len(vecs) < 40:
            vecs.append((lat, lon, got, bnd))
    print(f"municipality: {same}/{total} = {same / total:.2%} agree; "
          f"wrong ones flagged near boundary: {bnd_flag}/{total - same}")

    near_vecs = {1: [], 2: []}
    # nearest: compare watch data (quantised) against the original coordinates
    for kind, pts, name in ((1, sota, "SOTA"), (2, pota, "POTA")):
        bad = 0
        for i in range(300):
            lat, lon = 30 + rnd.random() * 15, 129 + rnd.random() * 16
            if w.muni(lat, lon)[0] < 0:
                continue
            d, label = w.nearest(kind, lat, lon)
            od, oref = min((dist(lat, lon, p[1], p[2]), p[0]) for p in pts)
            if label != oref and abs(d - od) > 5:
                bad += 1
        print(f"{name}: nearest differs from the original list in {bad} of the land points (beyond 5 m ties)")
        # test vectors: land positions (random 3rd meshes of the municipality tree), a few points of the list itself
        nv = 0
        while nv < NEAR_VECTORS:
            k = rnd.choice(keys)
            la, lo = mesh_origin(k)
            lat, lon = la + rnd.random() / 120, lo + rnd.random() / 80
            d, label = w.nearest(kind, lat, lon)
            od, oref = min((dist(lat, lon, p[1], p[2]), p[0]) for p in pts)
            assert label == oref or abs(d - od) <= 5, (kind, lat, lon, label, oref)
            near_vecs[kind].append((lat, lon, kind, label, d))
            nv += 1

    lines = ["import Toybox.Lang;", "import Toybox.Test;", "",
             "// Generated by tools/watchdata/watch_lookup.py from the Python reference. Do not edit.", ""]

    def nearest_lines(v):
        lat, lon, kind, label, d = v
        return [f"    r = GeoData.nearest({kind}, {lat:.7f}d, {lon:.7f}d);",
                f'    if (r == null || !(r[0] as String).equals("{label}") || ((r[1] as Double) - {d:.1f}d).abs() > 1.0d) {{',
                f'        logger.error("near {kind} {lat:.7f},{lon:.7f}: got " + r + " want {label} {d:.1f}");',
                "        ok = false;", "    }"]

    # positions near each other (same row, rows up and down in a group, other groups): GeoData.muniAt goes on
    # from its last decoded row when it can, so the order of these calls matters
    seq = []
    for _ in range(12):
        k = rnd.choice(keys)
        la, lo = mesh_origin(k)
        lat, lon = la + rnd.random() / 120, lo + rnd.random() / 80
        for dr, dc in ((0, 0), (0, 1), (1, 0), (2, 3), (1, 5), (0, 0), (-1, 0), (-5, 2), (9, -1), (30, 0), (-31, 7)):
            la2, lo2 = lat + dr / 120, lon + dc / 80
            got, bnd = w.muni(la2, lo2)
            seq.append((la2, lo2, got, bnd))
    lines += ["(:test)", "function geoMuniSequence(logger as Test.Logger) as Boolean {",
              "    var ok = true;", "    var r;"]
    for lat, lon, got, bnd in seq:
        lines += [f"    r = GeoData.muniAt({lat:.7f}d, {lon:.7f}d);",
                  f"    if (r[0] != {got} || r[1] != {str(bnd).lower()}) {{",
                  f'        logger.error("seq {lat:.7f},{lon:.7f}: got " + r + " want {got} {str(bnd).lower()}");',
                  "        ok = false;", "    }"]
    lines += ["    return ok;", "}", ""]
    lines += ["(:test)", "function geoDataMatchesReference(logger as Test.Logger) as Boolean {",
              "    var ok = true;", "    var r;"]
    for lat, lon, got, bnd in vecs:
        lines += [f"    r = GeoData.muniAt({lat:.7f}d, {lon:.7f}d);",
                  f"    if (r[0] != {got} || r[1] != {str(bnd).lower()}) {{",
                  f'        logger.error("muni {lat:.7f},{lon:.7f}: got " + r + " want {got} {str(bnd).lower()}");',
                  "        ok = false;", "    }"]
    for kind in (1, 2):
        for v in near_vecs[kind][:10]:
            lines += nearest_lines(v)
    lines += ["    return ok;", "}", ""]
    # all the nearest vectors, in pieces of 25
    for kind, nm in ((1, "Sota"), (2, "Pota")):
        for i in range(0, NEAR_VECTORS, 25):
            lines += ["(:test)", f"function geoNearest{nm}{i // 25}(logger as Test.Logger) as Boolean {{",
                      "    var ok = true;", "    var r;"]
            for v in near_vecs[kind][i:i + 25]:
                lines += nearest_lines(v)
            lines += ["    return ok;", "}", ""]

    # the whole municipality layer: checksum of the 80 x 80 symbols of every tile
    # (south to north, west to east: h = (h * 33 + sym) & 0xFFFFFF), same steps as GeoData.muniAt
    sums = {}
    cells = 0
    for c in sorted(w.tiles):
        h = 0
        if w.tiles[c][0]:
            for row in muni_grid(w.tiles[c][0]):
                for sym in row:
                    h = (h * 33 + sym) & 0xFFFFFF
            cells += 6400
        sums[c] = h
    codes = sorted(sums)
    for i in range(0, len(codes), TILES_PER_TEST):
        part = codes[i:i + TILES_PER_TEST]
        lines += ["(:test)", f"function geoMuniGrid{i // TILES_PER_TEST}(logger as Test.Logger) as Boolean {{",
                  "    var ok = true;",
                  f"    var codes = {part};".replace("[", "[").replace("]", "] as Array<Number>"),
                  f"    var sums = {[sums[c] for c in part]} as Array<Number>;",
                  "    for (var t = 0; t < codes.size(); t++) {",
                  "        var m = GeoData.loadTile(codes[t]) as String;",
                  "        var rg = GeoData.partRange(m, 0);",
                  "        var h = 0;",
                  "        if (rg[1] > rg[0]) {",
                  "            var a = new Array<Number>[80];",
                  "            for (var g = 0; g < 8; g++) {",
                  "                var sb = GeoData.symBits(GeoData.openGroup(m, rg[0], rg[1], g)[0]);",
                  "                for (var i = 0; i < 80; i++) { a[i] = 0; }",
                  "                for (var r = 0; r < 10; r++) {",
                  "                    GeoData.nextRow(a, sb);",
                  "                    for (var i = 0; i < 80; i++) { h = (h * 33 + a[i]) & 0xFFFFFF; }",
                  "                }",
                  "            }",
                  "        }",
                  "        if (h != sums[t]) {",
                  '            logger.error("tile " + codes[t] + ": checksum " + h + " want " + sums[t]);',
                  "            ok = false;", "        }", "    }", "    return ok;", "}", ""]
    n_tiles_test = (len(codes) + TILES_PER_TEST - 1) // TILES_PER_TEST
    (data / "source" / "DataTest.mc").write_text("\n".join(lines), encoding="utf-8")
    print(f"wrote {len(vecs)} municipality vectors, {NEAR_VECTORS} nearest vectors per kind, "
          f"checksums of {len(codes)} tiles ({cells} cells) in {n_tiles_test} test functions")


if __name__ == "__main__":
    main()
