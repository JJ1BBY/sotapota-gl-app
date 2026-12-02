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


class Watch:
    def __init__(self, data: Path):
        xml = (data / "resources" / "tiles.xml").read_text(encoding="utf-8")
        self.tiles = {}
        for m in re.finditer(r'<string id="t(\d+)">(.*?)</string>', xml):
            t = m.group(2)
            l1, l2 = int(t[0:6]), int(t[6:12])
            parts = [t[12:12 + l1], t[12 + l1:12 + l1 + l2], t[12 + l1 + l2:]]
            self.tiles[int(m.group(1))] = [base64.b64decode(x) for x in parts]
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
        runs = 1 + 2 * n + 160
        o = runs + int.from_bytes(m[1 + 2 * n + 2 * row: 3 + 2 * n + 2 * row], "little")
        cc = 0
        while True:
            v, cnt = m[o], m[o + 1]
            cc += cnt & 0x7F
            if col < cc:
                if v == 0xFF:
                    return -1, False
                return int.from_bytes(m[1 + 2 * v: 3 + 2 * v], "little"), bool(cnt & 0x80)
            o += 2

    def nearest(self, kind, lat, lon):
        size = 10 if kind == 1 else 6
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
                        label = f"{self.regions[b[o + 4]]}-{int.from_bytes(b[o + 6:o + 8], 'little'):03d}"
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
            if i < 40:
                vecs.append((lat, lon, kind, label, d))
        print(f"{name}: nearest differs from the original list in {bad} of the land points (beyond 5 m ties)")

    lines = ["import Toybox.Lang;", "import Toybox.Test;", "",
             "// Generated by tools/watchdata/watch_lookup.py from the Python reference. Do not edit.",
             "(:test)", "function geoDataMatchesReference(logger as Test.Logger) as Boolean {",
             "    var ok = true;", "    var r;"]
    for v in vecs:
        if len(v) == 4:
            lat, lon, got, bnd = v
            lines += [f"    r = GeoData.muniAt({lat:.7f}d, {lon:.7f}d);",
                      f"    if (r[0] != {got} || r[1] != {str(bnd).lower()}) {{",
                      f'        logger.error("muni {lat:.7f},{lon:.7f}: got " + r + " want {got} {str(bnd).lower()}");',
                      "        ok = false;", "    }"]
        else:
            lat, lon, kind, label, d = v
            lines += [f"    r = GeoData.nearest({kind}, {lat:.7f}d, {lon:.7f}d);",
                      f'    if (r == null || !(r[0] as String).equals("{label}") || ((r[1] as Double) - {d:.1f}d).abs() > 1.0d) {{',
                      f'        logger.error("near {kind} {lat:.7f},{lon:.7f}: got " + r + " want {label} {d:.1f}");',
                      "        ok = false;", "    }"]
    lines += ["    return ok;", "}", ""]
    (data / "source" / "DataTest.mc").write_text("\n".join(lines), encoding="utf-8")
    print(f"wrote {len(vecs)} vectors")


if __name__ == "__main__":
    main()
