import Toybox.Activity;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Position;
import Toybox.SensorHistory;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.Timer;
import Toybox.WatchUi;

// Full-screen app: grid locator, altitude and pressure, JCC/JCG, nearest SOTA summit and POTA park.
class GridView extends WatchUi.View {
    const RECOMPUTE_M = 20.0d;


    private var _lat as Double?;
    private var _lon as Double?;
    private var _quality as Number = Position.QUALITY_NOT_AVAILABLE;
    // results for the position at (_clat, _clon)
    private var _clat as Double?;
    private var _clon as Double?;
    private var _muni as Array<String> = ["", ""];
    private var _border as Boolean = false;
    private var _sota as Array? = null;
    private var _pota as Array? = null;
    private var _last as Boolean = false;   // the shown position is the last known one, not a fix
    // redraws the screen on its own (clock, pressure) even when no GPS position arrives
    private var _tick as Timer.Timer = new Timer.Timer();
    const TICK_MS = 5000;

    function initialize() {
        View.initialize();
        _page = initialPage();
        VisitLog.restore();
    }

    function onShow() as Void {
        AltFix.start();
        telOpen();
        // show the watch's last known position at once; a real fix replaces it
        onPosition(Position.getInfo());
        Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:onPosition));
        _tick.start(method(:onTick), TICK_MS, true);
        if (_stage != 0) { _work.start(method(:onWork), WORK_MS, false); }   // go on where onHide stopped
        previewFix();
    }

    function onTick() as Void {
        WatchUi.requestUpdate();
        telTick();
    }

    // Test builds (telemetry.jungle) log what the GPS and the sensors deliver (Telemetry.mc);
    // normal builds do nothing.
    (:notelemetry)
    private function telOpen() as Void {}
    (:notelemetry)
    private function telTick() as Void {}
    (:notelemetry)
    private function telPos(info as Position.Info) as Void {}
    // the summit calibration only on the summit (GPS and the listed point may each be 10 m off)
    (:notelemetry)
    private function calMax() as Double { return 100.0d; }
    (:notelemetry)
    private function telClose() as Void {}

    (:telemetry)
    private function telOpen() as Void { Telemetry.open(); }
    (:telemetry)
    private function telTick() as Void { Telemetry.tick(); }
    (:telemetry)
    private function telPos(info as Position.Info) as Void { Telemetry.pos(info); }
    // test builds: from anywhere, to try it at home
    (:telemetry)
    private function calMax() as Double { return 1.0e9d; }
    (:telemetry)
    private function telClose() as Void { Telemetry.close(); }

    // Preview builds (preview.jungle) start with a fixed position (Imperial Palace, Tokyo: a plain
    // case, not near a municipality boundary) so the
    // screen can be checked without driving the simulator's menus. Normal builds do nothing.
    (:preview)
    private function previewFix() as Void {
        _lat = 35.685175d;
        _lon = 139.752800d;
        _quality = Position.QUALITY_GOOD;
    }

    (:nopreview)
    private function previewFix() as Void {}

    function onHide() as Void {
        _tick.stop();
        _work.stop();
        Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPosition));
        telClose();
    }

    function onPosition(info as Position.Info) as Void {
        _quality = info.accuracy;
        telPos(info);
        var p = info.position;
        var fix = _quality >= Position.QUALITY_POOR;
        // a fix always wins; the last known position only until there is a fix
        if (p != null && (fix || (_quality == Position.QUALITY_LAST_KNOWN && (_lat == null || _last)))) {
            var d = p.toDegrees();
            var lat = d[0].toDouble();
            var lon = d[1].toDouble();
            // a watch without a position hands out an impossible one: keep "GPS wait"
            if (Grid.valid(lat, lon)) {
                _lat = lat;
                _lon = lon;
                _last = !fix;
            }
        }
        WatchUi.requestUpdate();
    }

    // what is still to look up for (_clat, _clon): 0 nothing, 3 the municipality, 1 the SOTA summit,
    // 2 the POTA park
    private var _stage as Number = 0;

    // runs the summit and the park lookups right after the municipality, each in its own call
    private var _work as Timer.Timer = new Timer.Timer();
    const WORK_MS = 50;

    // Looks up the municipality at a new position and returns true when it did; the nearest summit
    // and the nearest park follow in onWork, 50 ms apart. All three in one onUpdate, together with
    // the pressure trend, took too long for the watch: "Watchdog Tripped Error - Code Executed Too
    // Long" on a real Instinct 2X, 2026-12-09/10. Each call of the watch into the app does one of them.
    private function refresh(lat as Double, lon as Double) as Boolean {
        if (_stage != 0) { return false; }             // the lookups for the last position first
        if (_clat != null && GeoData.distance(lat, lon, _clat as Double, _clon as Double) < RECOMPUTE_M) {
            return false;
        }
        var first = _clat == null;
        _clat = lat;
        _clon = lon;
        if (first) {
            // first lookup since the start: when we are still at the stored place, show it at once
            // and do nothing else in this update, so the first screen is not held up; all three
            // lookups then follow in onWork and replace it
            var c = PlaceCache.load(lat, lon);
            if (c != null) {
                _sota = c[2] as Array?;
                _pota = c[3] as Array?;
                if (c[4] == true) {
                    _muni = c[0] as Array<String>;
                    _border = c[1] as Boolean;
                    _stage = 3;
                    _work.start(method(:onWork), WORK_MS, false);
                    return true;
                }
                // some tens of metres away: the stored summit and park until the lookups replace them
            }
        }
        lookupMuni();
        _stage = 1;
        _work.start(method(:onWork), WORK_MS, false);
        return true;
    }

    private function lookupMuni() as Void {
        var m = GeoData.muniAt(_clat as Double, _clon as Double);
        _muni = (m[0] as Number) >= 0 ? GeoData.muniText(m[0] as Number) : ["--", "no data"];
        _border = m[1] as Boolean;
    }

    function onWork() as Void {
        if (_stage == 3) {
            lookupMuni();
            _stage = 1;
            _work.start(method(:onWork), WORK_MS, false);
        } else if (_stage == 1) {
            _sota = GeoData.nearest(GeoData.KIND_SOTA, _clat as Double, _clon as Double);
            _stage = 2;
            _work.start(method(:onWork), WORK_MS, false);
        } else if (_stage == 2) {
            _pota = GeoData.nearest(GeoData.KIND_POTA, _clat as Double, _clon as Double);
            _stage = 0;
            PlaceCache.save(_clat as Double, _clon as Double, _muni, _border, _sota, _pota);
        }
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        if (_lat == null || _lon == null) {
            var s = Screen.sub();
            Screen.clock(dc, s[0], s[1]);
            dc.drawText(dc.getWidth() / 2, 78, Graphics.FONT_MEDIUM, "GPS wait", Graphics.TEXT_JUSTIFY_CENTER);
            return;
        }
        var lat = _lat as Double;
        var lon = _lon as Double;
        var busy = refresh(lat, lon);
        if (_stage == 0) { logVisits(); }          // only with all three parts for this position
        if (_page == 3) { drawLog(dc); return; }
        var baro = Env.altitude();
        var m = worstCase({
            :grid => Grid.locator(lat, lon, 3), :quality => _quality,
            :jcc => _muni[0], :name => _muni[1], :border => _border,
            :sota => _sota, :pota => _pota, :last => _last,
            :alt => AltFix.fix(baro), :hpa => Env.pressure(), :trend => Env.trend(!busy),
            :alt2 => previewAlt2()
        });
        if (_page == 0) {
            Screen.draw(dc, m);
        } else {
            var kind = _page == 1 ? GeoData.KIND_SOTA : GeoData.KIND_POTA;
            var r = (kind == GeoData.KIND_SOTA ? m[:sota] : m[:pota]) as Array?;
            Screen.detail(dc, kind, r, r == null ? "" : nameOf(kind, r), _page, m[:alt] as Number?);
        }
    }

    // --- visit log: only with a real GPS fix (not the last known position) ---
    private function logVisits() as Void {
        if (_last || _quality < Position.QUALITY_POOR) { return; }
        // near a municipality boundary the answer may flip; wait until clear of it
        if (!_border) { VisitLog.muni(_muni[0]); }
        var az = Screen.azState(_sota, AltFix.fix(Env.altitude()));
        if (az != null && az[0] == true) { VisitLog.place(VisitLog.KIND_SOTA, (_sota as Array)[0] as String); }
        var p = _pota;
        if (p != null && (p[1] as Double) <= VisitLog.POTA_NEAR_M) { VisitLog.place(VisitLog.KIND_POTA, p[0] as String); }
    }

    // --- pages: 0 summary, 1 nearest SOTA summit, 2 nearest POTA park, 3 visit log ---
    private var _page as Number = 0;
    private var _nameKey as String = "";
    private var _name as String = "";
    // log page: index of the newest entry shown, the index after the last one shown,
    // and the starts of the earlier screens (to go back with UP)
    private var _logTop as Number = 0;
    private var _logEnd as Number = 0;
    private var _logBack as Array<Number> = [];

    function turn(step as Number) as Void {
        if (_page == 3) {
            if (step > 0 && _logEnd < VisitLog.count()) {
                _logBack.add(_logTop);
                _logTop = _logEnd;
                WatchUi.requestUpdate();
                return;
            }
            if (step < 0 && _logBack.size() > 0) {
                _logTop = _logBack[_logBack.size() - 1];
                _logBack = _logBack.slice(0, _logBack.size() - 1);
                WatchUi.requestUpdate();
                return;
            }
        }
        _page = (_page + step + 4) % 4;
        if (_page == 3) { resetLog(); }
        WatchUi.requestUpdate();
    }

    private function resetLog() as Void {
        _logTop = 0;
        _logEnd = 0;
        _logBack = [];
    }

    // BACK: to the summary; from the summary let the system leave the app
    function home() as Boolean {
        if (_page == 0) { return false; }
        _page = 0;
        WatchUi.requestUpdate();
        return true;
    }

    function onLogPage() as Boolean { return _page == 3; }

    // --- altitude correction at a summit (AltFix.mc), from the SOTA page's menu ---
    function onSotaPage() as Boolean { return _page == 1; }

    // the nearest summit for the menu: [ref, height m, distance m, close enough], or null
    function calSummit() as Array? {
        var r = _sota;
        if (r == null || r.size() < 7 || r[6] == null) { return null; }
        var d = r[1] as Double;
        return [r[0], r[6], d, d <= calMax()];
    }

    // the wearer is on the nearest summit: its height becomes the altitude now
    function calSet() as Void {
        var c = calSummit();
        var baro = Env.altitude();
        if (c == null || baro == null || c[3] != true) { return; }
        AltFix.set(c[1] as Number, baro);
        WatchUi.requestUpdate();
    }

    function calClear() as Void {
        AltFix.clear();
        WatchUi.requestUpdate();
    }

    function clearLog() as Void {
        VisitLog.clear();
        resetLog();
        WatchUi.requestUpdate();
    }

    // second line of the log page: sending state, unsent count or the number of entries
    (:send)
    private function logStatus(n as Number) as String {
        var u = VisitLog.unsent();
        return !LogSender.status.equals("") ? LogSender.status
             : u > 0 ? "unsent " + u.toString() : n.toString() + (n == 1 ? " entry" : " entries");
    }

    (:nosend)
    private function logStatus(n as Number) as String {
        return n.toString() + (n == 1 ? " entry" : " entries");
    }

    // newest first; a date line whenever the day changes, then "HH:MM text"
    const LOG_Y0 = 62;
    const LOG_DY = 15;   // capitals and digits only: rows y + 5 .. y + 16, so 3 free rows between lines; the 6th line ends above the cut corner
    const LOG_ROWS = 6;

    private function drawLog(dc as Graphics.Dc) as Void {
        var s = Screen.sub();
        Screen.clock(dc, s[0], s[1]);
        Screen.pageDots(dc, 3);
        var n = VisitLog.count();
        // x 16: at x 12 the "L" touched the cut top-left corner (rows 21..32)
        dc.drawText(16, 16, Graphics.FONT_XTINY, "LOG", Graphics.TEXT_JUSTIFY_LEFT);
        var line = logStatus(n);
        dc.drawText(16, 34, Graphics.FONT_XTINY, line, Graphics.TEXT_JUSTIFY_LEFT);
        if (n == 0) {
            dc.drawText(dc.getWidth() / 2, 90, Graphics.FONT_SMALL, "no entries", Graphics.TEXT_JUSTIFY_CENTER);
            _logEnd = 0;
            return;
        }
        var row = 0;
        var extra = 0;      // 1 px more after each date line: its "/" reaches 1 row lower than digits
        var i = _logTop;
        var day = "";
        while (row < LOG_ROWS && i < n) {
            var e = VisitLog.entry(i);
            if (e == null) { break; }
            var t = Gregorian.info(new Time.Moment(e[0] as Number), Time.FORMAT_SHORT);
            var d = (t.month as Number).format("%02d") + "/" + (t.day as Number).format("%02d");
            if (!d.equals(day)) {
                if (row == LOG_ROWS - 1) { break; }    // a date line needs an entry below it
                day = d;
                dc.drawText(12, LOG_Y0 + row * LOG_DY + extra, Graphics.FONT_XTINY, d, Graphics.TEXT_JUSTIFY_LEFT);
                row++;
                extra++;
            }
            var text = e[2] as String;
            if ((e[1] as Number) == VisitLog.KIND_SOTA) { text = Screen.shortRef(text); }
            // x 24: the bottom row reaches row 160, where the cut corner hides columns up to 21
            dc.drawText(24, LOG_Y0 + row * LOG_DY + extra, Graphics.FONT_XTINY,
                        t.hour.format("%d") + ":" + t.min.format("%02d") + " " + text, Graphics.TEXT_JUSTIFY_LEFT);
            row++;
            i++;
        }
        _logEnd = i;
        // more below: a small triangle under the page dots
        if (_logEnd < n) { dc.fillPolygon([[3, 116], [9, 116], [6, 122]]); }
    }

    // r = [ref, distance, bearing, extra, tile code, record index] from GeoData.nearest
    private function nameOf(kind as Number, r as Array) as String {
        if (r.size() > 7) { return r[7] as String; }   // layout-check builds carry the name
        if (r.size() < 6) { return ""; }
        var key = kind.toString() + ":" + (r[4] as Number).toString() + ":" + (r[5] as Number).toString();
        if (!key.equals(_nameKey)) {
            _nameKey = key;
            _name = GeoData.pointName(kind, r[4] as Number, r[5] as Number);
        }
        return _name;
    }

    // Layout check builds (worst.jungle): the longest code, name and references in the data.
    (:worst)
    private function worstCase(m as Dictionary) as Dictionary {
        m[:jcc] = "JCC 402108";
        m[:name] = "Kitakyushu Yahatahigashi-ku";
        m[:border] = false;
        m[:last] = true;
        m[:alt] = WORST_ALT;
        m[:hpa] = 1013;
        m[:trend] = -1;
        m[:sota] = ["JA8/TC-088", 640.0d, 300.0d, "2291m 10pt", -1, -1, 2291, "Kagonotoyama (Higashikagonotoyama)"];
        m[:pota] = ["JP-2038", 9831.0d, 250.0d, "", -1, -1, null,
                    "Wakayama Prefecture Kii-fudoki-no-oka Museum of Archaeology and Folklore Prefectural Park"];
        return m;
    }

    // second municipality candidate near a boundary: not in the data yet; the preview
    // build shows Tokyo Station's real one (Chiyoda 100101) to try the layout
    (:preview)
    private function previewAlt2() as String? { return "100101"; }

    (:nopreview)
    private function previewAlt2() as String? { return null; }

    const WORST_ALT = 2270;    // 21 m below the worst-case summit: inside the activation zone

    // layout-check builds can open on a detail page
    (:showsota)
    private function initialPage() as Number { return 1; }

    (:showpota)
    private function initialPage() as Number { return 2; }

    (:nodetail)
    private function initialPage() as Number { return 0; }

    // layout check of the log page: opens on it, with sample entries (JCC/JCG codes, the longest
    // SOTA reference, POTA parks)
    (:showlog)
    private function initialPage() as Number {
        // the same seven entries every time (other preview builds log the place they show)
        VisitLog.clear();
        var e = [[VisitLog.KIND_MUNI, "JCC 402108"], [VisitLog.KIND_SOTA, "JA8/TC-088"],
                 [VisitLog.KIND_POTA, "JP-2038"], [VisitLog.KIND_MUNI, "JCC 100101"],
                 [VisitLog.KIND_SOTA, "JA/KN-022"], [VisitLog.KIND_MUNI, "JCC 1002"],
                 [VisitLog.KIND_POTA, "JP-0117"]];
        for (var i = 0; i < e.size(); i++) { VisitLog.add(e[i][0] as Number, e[i][1] as String); }
        return 3;
    }

    (:noworst)
    private function worstCase(m as Dictionary) as Dictionary { return m; }

    private function drawSubscreen(dc as Graphics.Dc) as Void {
        if (!(WatchUi has :getSubscreen)) { return; }
        var sub = WatchUi.getSubscreen();
        if (sub == null) { return; }
        var x = (sub.x as Number) + (sub.width as Number) / 2;
        var y = (sub.y as Number) + (sub.height as Number) / 2;
        var label = ["--", "LK", "1", "2", "3"][_quality] as String;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y - 20, Graphics.FONT_XTINY, "GPS", Graphics.TEXT_JUSTIFY_CENTER);
        dc.drawText(x, y - 4, Graphics.FONT_MEDIUM, label, Graphics.TEXT_JUSTIFY_CENTER);
    }
}
