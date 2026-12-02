"""Compare small ways of finding the municipality (hence JCC/JCG) from a position.

Ground truth: muniqt.bin from tools/geodata/build_areas.py (quadtree, cells about 29 m x 35 m, 99.9 % agreement
with the official N03 polygons). For each scheme we estimate the data size on the watch and the
share of random land points that get the same municipality code as the ground truth.

Schemes:
  voronoi        nearest representative point of each municipality (1 point per municipality)
  mesh1km        one value per 3rd mesh (about 1 km), the majority value inside it, rows run-length coded
  mesh1km+dN     as mesh1km, but meshes that contain a boundary keep their quadtree down to depth N
                 (N=1: 500 m, N=2: 250 m, N=3: 125 m)

  python -I tools/watchdata/study_muni.py [--tables build/tables] [--n 20000]
"""
from __future__ import annotations

import argparse
import collections
import math
import random
import struct
import zlib
from pathlib import Path

NODE = 0x80000000


def load(path: Path):
    b = path.read_bytes()
    depth = b[11]
    n, rsize, roff, naux, aoff = struct.unpack_from("<IIIII", b, 12)
    recs = {}
    for i in range(n):
        k, v = struct.unpack_from("<II", b, roff + 8 * i)
        recs[k] = v
    nodes = [struct.unpack_from("<IIII", b, aoff + 16 * i) for i in range(naux)]
    return depth, recs, nodes


def mesh_of(lat: float, lon: float):
    a = math.floor(lat * 120)
    bb = math.floor((lon - 100) * 80)
    code = (a // 80 * 100 + bb // 80) * 10000 + (a % 80 // 10 * 10 + bb % 80 // 10) * 100 + (a % 10) * 10 + bb % 10
    return a, bb, code


def mesh_origin(code: int):
    p, u = code // 1000000, code // 10000 % 100
    q, v = code // 1000 % 10, code // 100 % 10
    r, w = code // 10 % 10, code % 10
    lat = (p * 80 + q * 10 + r) / 120
    lon = (u * 80 + v * 10 + w) / 80 + 100
    return lat, lon


class Tree:
    def __init__(self, depth, recs, nodes):
        self.D, self.recs, self.nodes = depth, recs, nodes
        self._area = {}

    def lookup(self, lat, lon, maxd=None):
        D = self.D
        Y = math.floor(lat * 120 * (1 << D))
        X = math.floor((lon - 100) * 80 * (1 << D))
        _, _, code = mesh_of(lat, lon)
        v = self.recs.get(code, 0)
        sy, sx = Y & ((1 << D) - 1), X & ((1 << D) - 1)
        lvl = 0
        while v & NODE:
            if maxd is not None and lvl >= maxd:
                return self.majority(v)
            c = ((sy >> (D - 1 - lvl)) & 1) * 2 + ((sx >> (D - 1 - lvl)) & 1)
            v = self.nodes[v & ~NODE][c]
            lvl += 1
        return v

    def area(self, v, lvl=0):
        """Counter of value -> area (in finest cells) under v at level lvl."""
        if not v & NODE:
            return collections.Counter({v: 4 ** (self.D - lvl)})
        key = (v, lvl)
        if key not in self._area:
            c = collections.Counter()
            for ch in self.nodes[v & ~NODE]:
                c.update(self.area(ch, lvl + 1))
            self._area[key] = c
        return self._area[key]

    def majority(self, v, lvl=0):
        c = self.area(v, lvl)
        c.pop(0, None)
        return c.most_common(1)[0][0] if c else 0

    def truncated_bits(self, v, maxd, lvl=0):
        """Bits to store the subtree cut at maxd: 1 bit leaf/node, leaf = palette index."""
        if not v & NODE or lvl >= maxd:
            return [self.majority(v, lvl) if v & NODE else v], 1
        vals, bits = [], 1
        for ch in self.nodes[v & ~NODE]:
            a, b = self.truncated_bits(ch, maxd, lvl + 1)
            vals += a
            bits += b
        return vals, bits


def size_mesh(tree: Tree, maxd: int):
    """Bytes for a 1 km grid with boundary refinement to maxd, stored per 2nd mesh (10 x 10 meshes):
    rows of (u16 municipality index, u8 run) and, for refined meshes, a packed subtree."""
    by2 = collections.defaultdict(dict)
    for k, v in tree.recs.items():
        by2[k // 100][k % 100] = v
    total = 0
    blob = bytearray()
    for m2, cells in by2.items():
        runs, prev = [], None
        for i in range(100):
            v = cells.get(i, 0)
            leafv = v if not v & NODE else ("n", tree.majority(v)) if maxd == 0 else ("n", i)
            if leafv != prev:
                runs.append([leafv, 1])
                prev = leafv
            else:
                runs[-1][1] += 1
        total += 2 + 3 * len(runs)
        for r in runs:
            val = r[0][1] if isinstance(r[0], tuple) else r[0]
            blob += struct.pack("<HB", val % 65536, r[1])
        if maxd:
            for i, v in cells.items():
                if v & NODE:
                    vals, bits = tree.truncated_bits(v, maxd)
                    pal = sorted(set(vals))
                    idxbits = max(1, math.ceil(math.log2(len(pal)))) if len(pal) > 1 else 0
                    nb = 1 + 2 * len(pal) + math.ceil((bits + idxbits * len(vals)) / 8)
                    total += nb
                    blob += bytes(nb)
    return total, len(zlib.compress(bytes(blob), 9))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tables", default=str(Path(__file__).resolve().parents[2] / "build" / "tables"))
    ap.add_argument("--n", type=int, default=20000)
    args = ap.parse_args()
    tree = Tree(*load(Path(args.tables) / "muniqt.bin"))
    rnd = random.Random(1)
    keys = list(tree.recs)
    bkeys = [k for k, v in tree.recs.items() if v & NODE]

    def sample(ks, n):
        pts = []
        while len(pts) < n:
            k = rnd.choice(ks)
            la, lo = mesh_origin(k)
            lat, lon = la + rnd.random() / 120, lo + rnd.random() / 80
            t = tree.lookup(lat, lon)
            if t:
                pts.append((lat, lon, t))
        return pts

    allp, bndp = sample(keys, args.n), sample(bkeys, args.n // 4)

    # representative points: area-weighted centre of each municipality's 1 km meshes
    acc = collections.defaultdict(lambda: [0.0, 0.0, 0])
    for k, v in tree.recs.items():
        m = tree.majority(v) if v & NODE else v
        if not m:
            continue
        la, lo = mesh_origin(k)
        a = acc[m]
        a[0] += la + 1 / 240
        a[1] += lo + 1 / 160
        a[2] += 1
    reps = [(m, a[0] / a[2], a[1] / a[2]) for m, a in acc.items()]

    def voronoi(lat, lon):
        c = math.cos(math.radians(lat))
        return min(reps, key=lambda r: (r[1] - lat) ** 2 + ((r[2] - lon) * c) ** 2)[0]

    def score(fn, pts):
        return sum(1 for lat, lon, t in pts if fn(lat, lon) == t) / len(pts)

    print(f"municipalities {len(reps)}, 3rd meshes {len(keys)}, boundary meshes {len(bkeys)}")
    print(f"{'scheme':14s} {'bytes':>10s} {'zlib':>10s} {'all land':>9s} {'boundary':>9s}")
    vs = len(reps) * 8
    print(f"{'voronoi':14s} {vs:10d} {'':>10s} {score(voronoi, allp[:4000]):9.2%} {score(voronoi, bndp[:2000]):9.2%}")
    for d in (0, 1, 2, 3):
        size, z = size_mesh(tree, d)
        name = "mesh1km" if d == 0 else f"mesh1km+d{d}"
        f = lambda lat, lon, d=d: tree.lookup(lat, lon, maxd=d)
        print(f"{name:14s} {size:10d} {z:10d} {score(f, allp):9.2%} {score(f, bndp):9.2%}")


if __name__ == "__main__":
    main()
