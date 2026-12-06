# JA Ham Locator: SOTA POTA JCC Grid

[日本語](README.md) | English

A Connect IQ app and watch face for Garmin Instinct watches (176×176 and 166×166 black-and-white screens with a round subwindow at the top right), for amateur radio operators in Japan.

Supported models: Instinct 2X Solar (`instinct2x`), Instinct 2 / Solar / Dual Power / dēzl Edition (`instinct2`), Instinct 3 Solar / Solar Tactical 45mm and 50mm (`instinct3solar45mm`), Instinct E 45mm (`instincte45mm`), Instinct E 40mm (`instincte40mm`), Descent G1 / G1 Solar (`descentg1`).
Only the Instinct 2X Solar has been tried on a real watch. The other models were checked in the simulator, measuring every screen.

From the watch's GPS and barometer, fully offline, it shows:

- Maidenhead grid locator (6 characters), altitude, sea-level pressure and its 3-hour trend
- JCC/JCG code (the 2 digits of the prefecture number in bold), prefecture name (kanji) and municipality name. Near a municipal boundary the code band is drawn as an outline only
- The nearest SOTA summit and POTA park (reference, distance, bearing). A detail page shows the name, height and points
- A guide to the SOTA activation zone (within 25 m below the summit height), from the barometric altitude compared with the summit height

Screens (Instinct 2X Solar simulator; sample positions are the Imperial Palace and Mt Takao; the log shows 8 sample entries):

<table>
<tr>
<th width="20%" align="center">Summary</th>
<th width="20%" align="center">SOTA page</th>
<th width="20%" align="center">POTA page</th>
<th width="20%" align="center">Log page</th>
<th width="20%" align="center">Watch face</th>
</tr>
<tr>
<td width="20%" align="center"><img src="docs/images/app-summary.png" width="100%" alt="summary"></td>
<td width="20%" align="center"><img src="docs/images/app-sota.png" width="100%" alt="SOTA"></td>
<td width="20%" align="center"><img src="docs/images/app-pota.png" width="100%" alt="POTA"></td>
<td width="20%" align="center"><img src="docs/images/app-log.png" width="100%" alt="log"></td>
<td width="20%" align="center"><img src="docs/images/face.png" width="100%" alt="watch face"></td>
</tr>
</table>

**This repository contains no location data.** The data (SOTA, POTA, municipal boundaries and more) is fetched by each user from the official sources, and the build steps below turn it into watch data.

## App and watch face: the differences

Both use the same data and the same calculations. The first page (the summary) is drawn the same way.

| | App | Watch face |
|---|---|---|
| Position | Starts the GPS itself ("GPS wait" until it has a fix) | Cannot start the GPS. Uses the position the watch last had (from an activity, or from this app). With no position yet, it shows only the time and "no position yet" |
| Grid band | Filled for a current fix, outline for the last known position | Filled only for a current fix, outline otherwise |
| Pages | Summary, SOTA, POTA and log (4 pages) | Summary only |
| Buttons | Page switching, clearing the log, and so on | None (a watch face is always on screen) |
| Summit and park names | Shown on the SOTA and POTA pages | Not shown (reference numbers only) |
| Visit log | Recorded on the watch while a position is available | Not recorded |
| Sending the log | GitHub build of the app only (not in the store build) | None |
| Memory limit | About 92 KB | About 60 KB (so the detail-page code is left out) |
| Installing | Copy to `GARMIN\APPS`, open from the app list | Copy to the same place, choose it from the watch face list (long-press MENU) |

A watch face cannot get a position by itself. The expectation is that opening the app once to get a GPS fix makes the watch face show a position afterwards. What was checked on a real watch is only that the app shows a position; the watch face picking up the last position has not been checked on a real watch.

## Build it yourself

### 1. Preparation (once)

| What you need | Where to get it |
|---|---|
| Python 3.10 or later and NumPy (`pip install numpy`) | https://www.python.org/ |
| Java (used by the Connect IQ SDK) | for example Eclipse Temurin 17 or later |
| Connect IQ SDK and the device files for your watch | Garmin's SDK Manager (https://developer.garmin.com/connect-iq/sdk/). Sign in with a Garmin account and install the latest SDK and your watch (for example "Instinct 2X Solar") |
| A developer key (your own) | Create it with the commands below. Do not put it in Git, and do not lose it |

Creating a developer key (OpenSSL, also included in Git for Windows):

```powershell
mkdir $env:USERPROFILE\.garmin
openssl genrsa -out $env:USERPROFILE\.garmin\developer_key.pem 4096
openssl pkcs8 -topk8 -inform PEM -outform DER -in $env:USERPROFILE\.garmin\developer_key.pem -out $env:USERPROFILE\.garmin\developer_key.der -nocrypt
```

### 2. Fetch the source data

```powershell
python tools\selfbuild\fetch_sources.py
```

This saves the following in `sources\` (not tracked by Git). Before fetching, check each source's terms yourself (see "Data sources and terms" below).

| Saved to | Content | Source |
|---|---|---|
| `sources\n03\` | National Land Numerical Information "Administrative Areas" 2026 (5 files from a zip of about 770 MB) | MLIT, Japan |
| `sources\jcc\` | JCC/JCG tables (`munitable.csv` and others) | jl1nie/JCC-JCG-List (commit `fc0fec8c`) |
| `sources\jpost\` | Postal code data (romanised) | Japan Post |
| `sources\sota\summitslist.csv` | SOTA summit list | Summits on the Air |
| `sources\pota\all_parks_ext.csv` | POTA park list | Parks on the Air |

### 3. Build the data and the apps

```powershell
python tools\selfbuild\make_all.py
```

1. Builds the municipality tables (`build\tables\`; 10 to 30 minutes the first time)
2. Builds the watch data (`data\watch\`; only active summits in Japan for SOTA, only active parks in Japan for POTA)
3. Builds the app and the watch face signed with your own key (`bin\app.prg`, `bin\face.prg`)

If your SDK or key is somewhere else, give `--sdk` and `--key`. To refresh the SOTA/POTA lists, delete the files in `sources\sota\` and `sources\pota\` and repeat steps 2 and 3 (the municipality tables are not rebuilt).

### 4. Put it on the watch

The two built files are in `bin\` of this repository on your PC. Connect the watch by USB: it appears on the PC as a drive. Copy the two files into the `GARMIN\APPS` folder on that drive:

| File on the PC | Place on the watch |
|---|---|
| `bin\app.prg` (the app) | `<watch drive>:\GARMIN\APPS\app.prg` |
| `bin\face.prg` (the watch face) | `<watch drive>:\GARMIN\APPS\face.prg` |

Then eject the watch safely from the PC and unplug the USB cable. The watch loads the files.

- App: press the GPS button and pick "JA Ham Locator: SOTA POTA JCC Grid" from the app list. GPS or DOWN opens the SOTA page, then the POTA page, then the log page; UP goes back; BACK returns to the summary. The log page lists, newest first with date and time, the municipalities entered while a position was available (JCC/JCG, only when the code band is filled; an outline band, meaning near a boundary, is not logged), SOTA activation zones (a guide: within 25 m by barometric altitude) and POTA parks (within 300 m of the park's point). It holds up to 1000 entries on the watch; MENU clears them all
- Watch face: on the watch, long-press MENU (left, middle) → Watch Face → "JA Ham Locator Face: SOTA POTA JCC Grid"

### Where the buttons are

The app uses 4 of the Instinct's 5 buttons. (On all 6 supported models, the device definitions in the simulator put them in the same places.)

![Button positions](docs/images/buttons2-en.png)

(a schematic: the case shape differs a little from the real watch; the screen is a real simulator screen)

| Button | Place | What it does in the app |
|---|---|---|
| GPS | upper right | Picks the app from the app list. Inside the app: next page (SOTA, then POTA, then the log) |
| BACK | lower right | Back to the summary page. On the summary page it leaves the app |
| UP | left, middle | Previous page (on the log page it scrolls the log first). **Long-press = MENU**: on the log page, Send / Clear log (the store build asks to clear the log); on the watch screen, choosing the watch face |
| DOWN | lower left | Next page (same as GPS; on the log page it scrolls the log first) |
| LIGHT | upper left | Backlight. Not used by the app |

## Data sources and terms

The app is built on the assumption that each user fetches the data below and uses it under the terms of its source.

| Data | Source | Terms |
|---|---|---|
| Administrative areas (municipal boundaries) | National Land Numerical Information (MLIT, Japan) | CC BY 4.0 compatible. Credit: "Processed from National Land Numerical Information (Administrative Areas), MLIT" |
| JCC/JCG table | jl1nie/JCC-JCG-List | Apache License 2.0 |
| Romanised municipality names | Japan Post, postal code data | Japan Post does not claim copyright |
| SOTA summit list | Summits on the Air (sota.org.uk) | No published terms for redistributing the list. SOTA Japan replied that redistribution and use of the data are fine when provided free of charge (December 2026); commercial use of the list is declined and paid use is not permitted. The SOTA Management Team has been asked and has not replied |
| POTA park list | Parks on the Air (parksontheair.com) | POTA replied that the file may be used for now (December 2026). When a public API appears, the file may go away. The CSV also lists inactive parks (this tool uses only active ones) |
| Prefecture name font | Noto Sans JP (`common/resources/fonts/`) | SIL Open Font License 1.1 |

This is not an official SOTA or POTA app, and is not affiliated with either organisation. "Parks On The Air" is a registered service mark ("POTA" alone is not a trademark). The SOTA activation-zone display is only a guide; the SOTA rules decide.

## For developers

| Folder | Content |
|---|---|
| `app/` | The watch app (4 pages) |
| `face/` | The watch face (same layout as the app's first page; memory limit 60 KB) |
| `common/` | Shared code: `Grid`, `GeoData` (JCC/JCG and nearest-point lookup), `Designs` (screens), `Env` (altitude, pressure), `Draw` |
| `tools/selfbuild/` | Scripts to fetch the sources and build everything yourself |
| `tools/geodata/` | Tool that builds the municipality tables (`build_areas.py`) |
| `tools/watchdata/` | Tool that builds the watch data (`build_watch.py`) and a lookup check (`watch_lookup.py`) |
| `tools/fonts/` | Tool that builds the prefecture-name font |

- Preview builds (fixed position): `-f "app\monkey.jungle;app\preview.jungle"` (Imperial Palace), `-f "face\monkey.jungle;face\preview.jungle"` (Mt Takao). Save a screen with `pwsh tools\simshot.ps1 <prg> <png>`
- Unit tests: build the check vectors with `python tools\watchdata\watch_lookup.py`, build with `--unit-test`, and run `monkeydo.bat <prg> instinct2x /t` while the simulator is running
- The watch data format is described at the top of `tools/watchdata/build_watch.py`

## License

- Code in this repository: MIT License (`LICENSE`)
- Prefecture name font (`common/resources/fonts/pref.png`, `pref.fnt`): SIL Open Font License 1.1 (made from Noto Sans JP; `common/resources/fonts/OFL-NotoSansJP.txt`)
- Data: not included in this repository. Data fetched with `fetch_sources.py` is under the terms of each source

If you distribute your own build, change the app IDs (`id` in `app/manifest.xml` and `face/manifest.xml`) to new UUIDs.
