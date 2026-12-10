import Toybox.Activity;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Position;
import Toybox.System;
import Toybox.WatchUi;

// Watch face: the app's first page (grid, altitude/pressure, JCC/JCG, nearest SOTA/POTA,
// clock in the subwindow). A watch face cannot start the GPS: it uses the position the watch
// last had (from an activity, the Grid Locator app, ...). The grid band is drawn as an outline
// unless that position is a current fix.
class GridFaceView extends WatchUi.WatchFace {
    const RECOMPUTE_M = 20.0d;

    private var _clat as Double?;
    private var _clon as Double?;
    private var _muni as Array<String> = ["", ""];
    private var _border as Boolean = false;
    private var _sota as Array? = null;
    private var _pota as Array? = null;

    function initialize() {
        WatchFace.initialize();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);

        var fix = position();
        if (fix == null) {
            // no position yet: a plain clock until one is known
            var s = Screen.sub();
            Screen.clock(dc, s[0], s[1]);
            dc.drawText(dc.getWidth() / 2, 56, Graphics.FONT_NUMBER_HOT, Screen.timeText(), Graphics.TEXT_JUSTIFY_CENTER);
            dc.drawText(dc.getWidth() / 2, 112, Graphics.FONT_XTINY, "no position yet", Graphics.TEXT_JUSTIFY_CENTER);
            dc.drawText(dc.getWidth() / 2, 130, Graphics.FONT_XTINY, "open Grid Locator", Graphics.TEXT_JUSTIFY_CENTER);
            return;
        }
        var lat = fix[0] as Double;
        var lon = fix[1] as Double;
        refresh(lat, lon);
        Screen.draw(dc, {
            :grid => Grid.locator(lat, lon, 3), :quality => fix[2],
            :jcc => _muni[0], :name => _muni[1], :border => _border,
            :sota => _sota, :pota => _pota, :last => (fix[2] as Number) < Position.QUALITY_POOR,
            :alt => Env.altitude(), :hpa => Env.pressure(), :trend => Env.trend(),
            :alt2 => null
        });
    }

    // [lat, lon, quality] of the watch's latest position, or null
    private function position() as Array? {
        var pv = previewLocation();
        if (pv != null) { return pv; }
        var info = Position.getInfo();
        var loc = info.position;
        var q = info.accuracy;
        if (loc == null) {
            var a = Activity.getActivityInfo();
            if (a != null) { loc = a.currentLocation; }
            q = Position.QUALITY_LAST_KNOWN;
        }
        if (loc == null) { return null; }
        var d = loc.toDegrees();
        var lat = d[0].toDouble();
        var lon = d[1].toDouble();
        if (!Grid.valid(lat, lon)) { return null; }        // "no position" reported as 0,0 or 180,180
        return [lat, lon, q];
    }

    private function refresh(lat as Double, lon as Double) as Void {
        if (_clat != null && GeoData.distance(lat, lon, _clat as Double, _clon as Double) < RECOMPUTE_M) {
            return;
        }
        _clat = lat;
        _clon = lon;
        var m = GeoData.muniAt(lat, lon);
        _muni = (m[0] as Number) >= 0 ? GeoData.muniText(m[0] as Number) : ["--", "no data"];
        GeoData.releaseMuni();
        _border = m[1] as Boolean;
        _sota = GeoData.nearest(GeoData.KIND_SOTA, lat, lon);
        _pota = GeoData.nearest(GeoData.KIND_POTA, lat, lon);
    }

    // Preview builds (preview.jungle) use a fixed position (Mt Takao summit: a plain case, not near a
    // municipality boundary) shown as last known.
    (:preview)
    private function previewLocation() as Array? {
        return [35.625100d, 139.243600d, Position.QUALITY_LAST_KNOWN];
    }

    (:nopreview)
    private function previewLocation() as Array? { return null; }
}
