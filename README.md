# JA Ham Locator: SOTA POTA JCC Grid

日本語 | [English](README.en.md)

Garmin Instinct 系（176×176 と 166×166 の白黒画面、右上に丸い小窓）向けの Connect IQ アプリとウォッチフェイス。
対応機種：Instinct 2X Solar（`instinct2x`）、Instinct 2 / Solar / Dual Power / dēzl Edition（`instinct2`）、
Instinct 3 Solar / Solar Tactical 45mm・50mm（`instinct3solar45mm`）、Instinct E 45mm（`instincte45mm`）、
Instinct E 40mm（`instincte40mm`）、Descent G1 / G1 Solar（`descentg1`）。
実機で確かめたのは Instinct 2X Solar だけ。ほかはシミュレーターで全画面を実測した。
時計の GPS と気圧計から、オフラインで次を表示する。

- グリッドロケーター（6 桁）、標高、海面気圧と 3 時間の傾向
- JCC/JCG（県番号の 2 桁を太字）、都道府県名（漢字）、市区町村名。境界の近くは枠だけの帯
- 最寄りの SOTA 山頂と POTA 公園（参照番号、距離、方位）。詳しい頁で名前、標高、点数
- SOTA の運用範囲（山頂から 25 m 以内）の目安（気圧高度と山頂の標高の比較）

画面（Instinct 2X Solar のシミュレーター。見本の位置は皇居と高尾山。記録は見本の 8 件）:

<table>
<tr>
<th width="20%" align="center">まとめの頁</th>
<th width="20%" align="center">SOTA の頁</th>
<th width="20%" align="center">POTA の頁</th>
<th width="20%" align="center">記録の頁</th>
<th width="20%" align="center">ウォッチフェイス</th>
</tr>
<tr>
<td width="20%" align="center"><img src="docs/images/app-summary.png" width="100%" alt="まとめ"></td>
<td width="20%" align="center"><img src="docs/images/app-sota.png" width="100%" alt="SOTA"></td>
<td width="20%" align="center"><img src="docs/images/app-pota.png" width="100%" alt="POTA"></td>
<td width="20%" align="center"><img src="docs/images/app-log.png" width="100%" alt="記録"></td>
<td width="20%" align="center"><img src="docs/images/face.png" width="100%" alt="ウォッチフェイス"></td>
</tr>
</table>

**このリポジトリには、地点のデータは入っていない。** SOTA、POTA、市区町村の境界などのデータは、
使う人が自分で公式の配布元から取得し、下の手順で時計用のデータを作ってビルドする。

## アプリとウォッチフェイスの違い

どちらも同じデータと同じ計算を使う。画面の 1 頁目（まとめ）は同じ作り。

| | アプリ | ウォッチフェイス |
|---|---|---|
| 位置 | 自分で GPS を起動して測る（つかまるまで「GPS wait」） | GPS を起動できない。時計が最後に持っていた位置（アクティビティやこのアプリが測ったもの）を使う。位置がまだないときは、時刻と「no position yet」だけを出す |
| グリッドの帯 | 現在の測位のときは塗りつぶし、最後の位置のときは枠だけ | 現在の測位のときだけ塗りつぶし、それ以外は枠だけ |
| 頁 | まとめ、SOTA、POTA、記録の 4 頁 | まとめだけ |
| ボタン | 頁の切り替え、記録の消去など | なし（時計の画面に常時出る） |
| 山名・公園名 | SOTA と POTA の頁で表示 | 表示しない（参照番号だけ） |
| 訪問の記録 | GPS で位置が取れている間、時計に記録する | 記録しない |
| 記録の送信 | GitHub 版のアプリだけ（ストア版にはない） | なし |
| メモリーの上限 | 約 92 KB | 約 60 KB（このため詳しい頁のコードを入れていない） |
| 時計に入れる | `GARMIN\APPS` にコピーして、アプリの一覧から開く | 同じ場所にコピーして、MENU 長押しのウォッチフェイスから選ぶ |

ウォッチフェイスだけでは位置が取れない。一度アプリを開いて GPS をつかまえておくと、そのあとウォッチフェイスに位置が出る想定（実機で確かめたのは、アプリで位置が出ることまで。ウォッチフェイスが最後の位置を拾う動きは、実機では未確認）。

## 自分でビルドする

### 1. 準備（一度だけ）

| 必要なもの | 入手先 |
|---|---|
| Python 3.10 以上と NumPy（`pip install numpy`） | https://www.python.org/ |
| Java（Connect IQ SDK が使う） | 例: Eclipse Temurin 17 以上 |
| Connect IQ SDK と時計のデバイスのファイル | Garmin の SDK Manager（https://developer.garmin.com/connect-iq/sdk/）。Garmin のアカウントでサインインして、最新の SDK と、使う時計（例：「Instinct 2X Solar」）を入れる |
| 開発者の鍵（自分のもの） | 下のコマンドで作る。Git に入れない、なくさない |

開発者の鍵の作り方（OpenSSL。Git for Windows にも入っている）:

```powershell
mkdir $env:USERPROFILE\.garmin
openssl genrsa -out $env:USERPROFILE\.garmin\developer_key.pem 4096
openssl pkcs8 -topk8 -inform PEM -outform DER -in $env:USERPROFILE\.garmin\developer_key.pem -out $env:USERPROFILE\.garmin\developer_key.der -nocrypt
```

### 2. データの元を取得する

```powershell
python tools\selfbuild\fetch_sources.py
```

`sources\` に次を保存する（Git には入らない）。取得する前に、各配布元の利用条件を自分で確かめること
（下の「データの出典と条件」）。

| 保存先 | 中身 | 配布元 |
|---|---|---|
| `sources\n03\` | 国土数値情報「行政区域」2026 年版（zip 約 770 MB から 5 ファイル） | 国土交通省 |
| `sources\jcc\` | JCC/JCG の対応表（`munitable.csv` ほか） | jl1nie/JCC-JCG-List（コミット `fc0fec8c`） |
| `sources\jpost\` | 郵便番号データ（ローマ字） | 日本郵便 |
| `sources\sota\summitslist.csv` | SOTA の山頂の一覧 | Summits on the Air |
| `sources\pota\all_parks_ext.csv` | POTA の公園の一覧 | Parks on the Air |

### 3. データを作ってビルドする

```powershell
python tools\selfbuild\make_all.py
```

1. 市区町村の表を作る（`build\tables\`。初回は 10〜30 分）
2. 時計用のデータを作る（`data\watch\`。SOTA は日本の有効な山頂、POTA は日本の有効な公園だけ）
3. 自分の鍵でアプリとウォッチフェイスをビルドする（`bin\app.prg`、`bin\face.prg`）

SDK の場所や鍵の場所が違うときは `--sdk`、`--key` で指定する。SOTA/POTA の一覧を新しくしたら、
`sources\sota\`、`sources\pota\` のファイルを消して 2 と 3 をやり直す（市区町村の表は作り直さない）。

### 4. 時計に入れる

ビルドした 2 つのファイルは、PC のこのリポジトリの `bin\` に出来る。時計を USB でつなぐと、時計が PC のドライブとして見える。その中の `GARMIN\APPS` フォルダーに、次の 2 つをコピーする。

| PC のファイル | 時計の中の場所 |
|---|---|
| `bin\app.prg`（アプリ） | `<時計のドライブ>:\GARMIN\APPS\app.prg` |
| `bin\face.prg`（ウォッチフェイス） | `<時計のドライブ>:\GARMIN\APPS\face.prg` |

コピーしたら、PC から時計を安全に取り外して（イジェクト）、USB を抜く。時計がファイルを読み込む。

- アプリ: GPS ボタン → アプリの一覧から「JA Ham Locator: SOTA POTA JCC Grid」。GPS または DOWN で SOTA、POTA の詳しい頁、記録の頁、UP で戻る、BACK でまとめの頁。記録の頁は、GPS で位置が取れている間に入った市区町村（JCC/JCG。番号が白い帯のときだけで、枠だけ＝境界の近くのときは記録しない）、SOTA の AZ（気圧高度で 25 m 以内の目安）、POTA の公園の点から 300 m 以内を、日時とともに新しい順に表示する（時計の中に最大 1000 件。MENU で全部消す）
- ウォッチフェイス: 時計の画面で MENU（左の真ん中）を長押し → ウォッチフェイス → 「JA Ham Locator Face: SOTA POTA JCC Grid」

### ボタンの位置

Instinct の 5 つのボタンのうち、このアプリは 4 つを使う（対応の 6 機種とも、シミュレーターの機種データで同じ位置であることを確かめた）。

![ボタンの位置](docs/images/buttons2-ja.png)

（模式図。時計の形は実物と少し違う。画面はシミュレーターの実際の画面）

| ボタン | 位置 | アプリでの働き |
|---|---|---|
| GPS | 右の上 | アプリの一覧から選ぶ。アプリの中では次の頁（SOTA → POTA → 記録）へ |
| BACK | 右の下 | まとめの頁へ戻る。まとめの頁で押すとアプリを終わる |
| UP | 左の真ん中 | 前の頁へ（記録の頁では、まず記録を上へ送る）。**長押しで MENU**：記録の頁では「送信／消去」（ストア版は「消去」の確認）、時計の画面では、ウォッチフェイスの選択 |
| DOWN | 左の下 | 次の頁へ（GPS と同じ。記録の頁では、まず記録を下へ送る） |
| LIGHT | 左の上 | ライト。アプリでは使わない |

## データの出典と条件

このアプリは、次のデータを使う人が自分で取得して使う前提で作っている。配布元の条件に従うこと。

| データ | 配布元 | 条件 |
|---|---|---|
| 行政区域（市区町村の境界） | 国土数値情報（国土交通省） | CC BY 4.0 互換。「国土数値情報（行政区域データ）（国土交通省）を加工して作成」 |
| JCC/JCG の対応表 | jl1nie/JCC-JCG-List | Apache License 2.0 |
| 市区町村名のローマ字 | 日本郵便 郵便番号データ | 日本郵便は著作権を主張していない |
| SOTA の山頂の一覧 | Summits on the Air（sota.org.uk） | 一覧の再配布の条件は公開されていない。SOTA 日本支部から「無償で提供される場合はデータ利用、再配布に問題はございません」と回答あり（2026-12）。リストを使った商業活動はお断り、有償は許諾しない。SOTA 本部には問い合わせ中 |
| POTA の公園の一覧 | Parks on the Air（parksontheair.com） | POTA から「今は使ってよい」と回答あり（2026-12）。ただし公開の API ができると、この一覧のファイルはなくなるかもしれない。CSV には無効な公園も入っている（このツールは有効な公園だけを使う） |
| 都道府県名のフォント | Noto Sans JP（`common/resources/fonts/`） | SIL Open Font License 1.1 |

このアプリは SOTA、POTA の公式のアプリではなく、両団体とは関係がない。「Parks On The Air」は登録サービスマーク（「POTA」は商標ではない）。
SOTA の運用範囲の表示は目安で、正式な判断は SOTA のルールによる。

## 開発者向け

| フォルダ | 内容 |
|---|---|
| `app/` | ウォッチアプリ（4 頁） |
| `face/` | ウォッチフェイス（アプリの 1 頁目と同じ構成。メモリーの上限 60 KB） |
| `common/` | 共通: `Grid`、`GeoData`（JCC/JCG と最寄りの検索）、`Designs`（画面）、`Env`（標高、気圧）、`Draw` |
| `tools/selfbuild/` | 自分でビルドするための取得とビルドのスクリプト |
| `tools/geodata/` | 市区町村の表を作る道具（`build_areas.py`） |
| `tools/watchdata/` | 時計用のデータを作る道具（`build_watch.py`）と照合（`watch_lookup.py`） |
| `tools/fonts/` | 都道府県名のフォントを作る道具 |

- 確認用のビルド（位置を固定）: `-f "app\monkey.jungle;app\preview.jungle"`（皇居）、
  `-f "face\monkey.jungle;face\preview.jungle"`（高尾山）。`pwsh tools\simshot.ps1 <prg> <png>` で画面を保存
- 単体テスト: `python tools\watchdata\watch_lookup.py` で照合用のベクトルを作り、`--unit-test` を付けてビルドして、
  シミュレーター起動中に `monkeydo.bat <prg> instinct2x /t`
- 時計用のデータの形式は `tools/watchdata/build_watch.py` の先頭に書いてある

## ライセンス

- このリポジトリのコード: MIT License（`LICENSE`）
- 都道府県名のフォント（`common/resources/fonts/pref.png`、`pref.fnt`）: SIL Open Font License 1.1
  （Noto Sans JP から作成。`common/resources/fonts/OFL-NotoSansJP.txt`）
- データ: このリポジトリには含まれない。`fetch_sources.py` で取得したデータは、それぞれの配布元の条件に従う

アプリの ID（`app/manifest.xml`、`face/manifest.xml` の `id`）は、自分で配布するならば新しい UUID に変えること。
