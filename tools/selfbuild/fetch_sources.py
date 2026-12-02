"""Download the public source data for building the watch data yourself.

  python tools/selfbuild/fetch_sources.py [--dest sources] [--skip-n03]

Everything goes to <dest>/ (not in Git). Files already there are kept, so the script can be run
again to fill in what is missing. Read and accept each source's terms yourself (README,
"Data sources"): this project does not distribute any of this data.

  <dest>/n03/N03-20260101.{shp,dbf,shx,prj,cpg}   国土数値情報 行政区域 2026 (zip about 770 MB)
  <dest>/jcc/munitable.csv, jcc-list-utf8.csv, jcg-list-utf8.csv, LICENSE   jl1nie/JCC-JCG-List
  <dest>/jpost/KEN_ALL_ROME.CSV                   日本郵便 郵便番号データ（ローマ字）
  <dest>/sota/summitslist.csv                     SOTA summit list
  <dest>/pota/all_parks_ext.csv                   POTA park list

Standard library only.
"""
from __future__ import annotations

import argparse
import io
import sys
import urllib.request
import zipfile
from pathlib import Path

N03_URL = "https://nlftp.mlit.go.jp/ksj/gml/data/N03/N03-2026/N03-20260101_GML.zip"
N03_BASE = "N03-20260101"
JCC_COMMIT = "fc0fec8c7a05023b40090d46136f67fbf603ff03"
JCC_URL = "https://raw.githubusercontent.com/jl1nie/JCC-JCG-List/" + JCC_COMMIT + "/{}"
JCC_FILES = ["munitable.csv", "jcc-list-utf8.csv", "jcg-list-utf8.csv", "LICENSE"]
JPOST_URL = "https://www.post.japanpost.jp/service/search/zipcode/download/roman/KEN_ALL_ROME.zip"
SOTA_URLS = ["https://www.sotadata.org.uk/summitslist.csv", "https://storage.sota.org.uk/summitslist.csv"]
POTA_URL = "https://pota.app/all_parks_ext.csv"
UA = "garmin-sotapota-fetch/1.0"


def get(url: str) -> bytes:
    print(f"  GET {url}", flush=True)
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=600) as r:
        return r.read()


def save(path: Path, data: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    print(f"  -> {path} ({len(data):,} bytes)")


def fetch_n03(dest: Path) -> None:
    want = [f"{N03_BASE}.{e}" for e in ("shp", "dbf", "shx", "prj", "cpg")]
    if all((dest / "n03" / w).exists() for w in want):
        print("n03: already there")
        return
    print("n03: 国土数値情報 行政区域 (about 770 MB, this takes a while)")
    z = zipfile.ZipFile(io.BytesIO(get(N03_URL)))
    for name in z.namelist():
        base = name.rsplit("/", 1)[-1]
        if base in want:
            save(dest / "n03" / base, z.read(name))


def fetch_jcc(dest: Path) -> None:
    print(f"jcc: JCC-JCG-List at {JCC_COMMIT[:8]}")
    for f in JCC_FILES:
        if not (dest / "jcc" / f).exists():
            save(dest / "jcc" / f, get(JCC_URL.format(f)))


def fetch_jpost(dest: Path) -> None:
    if (dest / "jpost" / "KEN_ALL_ROME.CSV").exists():
        print("jpost: already there")
        return
    print("jpost: 郵便番号データ（ローマ字）")
    z = zipfile.ZipFile(io.BytesIO(get(JPOST_URL)))
    for name in z.namelist():
        if name.upper().endswith("KEN_ALL_ROME.CSV"):
            save(dest / "jpost" / "KEN_ALL_ROME.CSV", z.read(name))


def fetch_sota(dest: Path) -> None:
    p = dest / "sota" / "summitslist.csv"
    if p.exists():
        print("sota: already there")
        return
    print("sota: summit list")
    for url in SOTA_URLS:
        try:
            save(p, get(url))
            return
        except Exception as e:                      # try the next mirror
            print(f"  failed: {e}")
    sys.exit("sota: could not download the summit list")


def fetch_pota(dest: Path) -> None:
    p = dest / "pota" / "all_parks_ext.csv"
    if p.exists():
        print("pota: already there")
        return
    print("pota: park list")
    save(p, get(POTA_URL))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dest", default="sources")
    ap.add_argument("--skip-n03", action="store_true", help="do not fetch the 770 MB boundary zip")
    args = ap.parse_args()
    dest = Path(args.dest)
    if not args.skip_n03:
        fetch_n03(dest)
    fetch_jcc(dest)
    fetch_jpost(dest)
    fetch_sota(dest)
    fetch_pota(dest)
    print("done")


if __name__ == "__main__":
    main()
