"""Build the watch data from the sources you downloaded, then the app and the watch face.

  python tools/selfbuild/make_all.py [--sources sources] [--key PATH] [--sdk PATH] [--rebuild-areas]

Steps:
  1. tools/geodata/build_areas.py --no-towns : municipality tables from 国土数値情報 + JCC-JCG-List
     (build/tables/muni.bin, muniqt.bin; 10-30 minutes, needs NumPy; skipped when already built)
  2. tools/watchdata/build_watch.py           : watch resources in data/watch/ and data/watchnames/ (app only; with the official
                                                SOTA and POTA lists)
  3. monkeyc                                   : bin/app.prg (JA Ham Locator: SOTA POTA JCC Grid), bin/face.prg (watch face),
                                                signed with your own developer key
Copy bin/app.prg and bin/face.prg to GARMIN/APPS on the watch.
"""
from __future__ import annotations

import argparse
import os
import platform
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEVICE = "instinct2x"


def default_sdk() -> Path | None:
    cands = [Path(os.environ.get("APPDATA", "")) / "Garmin" / "ConnectIQ" / "current-sdk.cfg",
             Path.home() / "Library" / "Application Support" / "Garmin" / "ConnectIQ" / "current-sdk.cfg",
             Path.home() / ".Garmin" / "ConnectIQ" / "current-sdk.cfg"]
    for c in cands:
        if c.is_file():
            return Path(c.read_text(encoding="utf-8").strip())
    return None


def run(cmd: list[str]) -> None:
    print("$ " + " ".join(cmd), flush=True)
    subprocess.run(cmd, check=True, cwd=ROOT)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--sources", default="sources", help="folder filled by fetch_sources.py")
    ap.add_argument("--key", default=str(Path.home() / ".garmin" / "developer_key.der"),
                    help="your Connect IQ developer key (DER)")
    ap.add_argument("--sdk", help="Connect IQ SDK folder (default: the SDK Manager's current SDK)")
    ap.add_argument("--rebuild-areas", action="store_true", help="rebuild the municipality tables")
    args = ap.parse_args()

    src = (ROOT / args.sources).resolve() if not Path(args.sources).is_absolute() else Path(args.sources)
    for need in ("n03/N03-20260101.shp", "jcc/munitable.csv", "jpost/KEN_ALL_ROME.CSV",
                 "sota/summitslist.csv", "pota/all_parks_ext.csv"):
        if not (src / need).exists():
            sys.exit(f"missing {src / need}: run tools/selfbuild/fetch_sources.py first")
    key = Path(args.key)
    if not key.is_file():
        sys.exit(f"missing developer key {key} (README: 開発者の鍵)")
    sdk = Path(args.sdk) if args.sdk else default_sdk()
    if sdk is None or not (sdk / "bin").is_dir():
        sys.exit("Connect IQ SDK not found: install it with the SDK Manager or pass --sdk")
    monkeyc = sdk / "bin" / ("monkeyc.bat" if platform.system() == "Windows" else "monkeyc")

    py = sys.executable
    tables = ROOT / "build" / "tables"
    if args.rebuild_areas or not (tables / "muniqt.bin").exists() or not (tables / "muni.bin").exists():
        run([py, "tools/geodata/build_areas.py", "--src", str(src), "--out", str(tables), "--no-towns"])
    run([py, "tools/watchdata/build_watch.py", "--tables", str(tables), "--src", str(src),
         "--sota-csv", str(src / "sota" / "summitslist.csv"),
         "--pota-csv", str(src / "pota" / "all_parks_ext.csv")])
    (ROOT / "bin").mkdir(exist_ok=True)
    for jungle, out in (("app/monkey.jungle", "bin/app.prg"), ("face/monkey.jungle", "bin/face.prg")):
        run([str(monkeyc), "-f", jungle, "-d", DEVICE, "-o", out, "-y", str(key), "-l", "3"])
    print("\nDone. Copy bin/app.prg and bin/face.prg to GARMIN/APPS on the watch.")


if __name__ == "__main__":
    main()
