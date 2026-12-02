# tools/geodata

市区町村の表（`muni.bin`、`muniqt.bin`）を、国土数値情報「行政区域」と JCC-JCG-List から作る道具。
普通は `tools/selfbuild/make_all.py` が呼ぶので、直接使う必要はない。

```powershell
python tools\geodata\build_areas.py --src sources --out build\tables --no-towns
```

- `build_areas.py`: 境界の多角形を約 30 m の升目に塗り分け、3 次メッシュ（約 1 km）ごとの四分木にする。NumPy を使う。全国で 10〜30 分
- `shp.py`、`dbf.py`: シェープファイルの読み込み。`meshcode.py`: 地域メッシュの計算。`geofile.py`: 表のファイルの共通ヘッダー
- 時計用には、この表を `tools/watchdata/build_watch.py` が 1 km の升目に縮める（精度は README の「データ」の項）
