import Toybox.Activity;
import Toybox.Lang;
import Toybox.SensorHistory;
import Toybox.System;
import Toybox.Time;

// Altitude, sea-level pressure and the 3-hour pressure trend from the watch's sensors
// (shared by the app and the watch face).
module Env {
    const TREND_EVERY_MS = 300000;      // recompute the pressure trend every 5 minutes
    const TREND_HPA = 1.0d;             // 3-hour change counted as rising / falling

    var _trend as Number? = null;
    var _trendAt as Number = -TREND_EVERY_MS;

    // altitude in m (barometric, from the watch's sensors), or null
    function altitude() as Number? {
        var a = Activity.getActivityInfo();
        if (a != null && a.altitude != null) { return (a.altitude as Float).toNumber(); }
        return null;
    }

    // sea-level pressure in hPa, or null
    function pressure() as Number? {
        var a = Activity.getActivityInfo();
        if (a != null && a.meanSeaLevelPressure != null) {
            return ((a.meanSeaLevelPressure as Float) / 100.0 + 0.5).toNumber();
        }
        return null;
    }

    // +1 rising, -1 falling, 0 steady over the last 3 hours (pressure history), null if unknown
    function trend() as Number? {
        var now = System.getTimer();
        if (now - _trendAt < TREND_EVERY_MS) { return _trend; }
        _trendAt = now;
        _trend = null;
        if (!(Toybox has :SensorHistory) || !(SensorHistory has :getPressureHistory)) { return null; }
        // Only the two ends of the 3 hours are read, a few samples each. Walking the whole history
        // tripped the watchdog on a real Instinct 2X (2026-12-09/10, app and watch face: "Code
        // Executed Too Long" in this loop), so the number of samples must not matter.
        var newest = edge(SensorHistory.ORDER_NEWEST_FIRST);
        var oldest = edge(SensorHistory.ORDER_OLDEST_FIRST);
        if (oldest == null || newest == null) { return null; }
        var d = ((newest as Float) - (oldest as Float)) / 100.0d;
        _trend = d >= TREND_HPA ? 1 : d <= -TREND_HPA ? -1 : 0;
        return _trend;
    }

    const EDGE_TRIES = 8;               // samples looked at from one end of the history
    const EDGE_S = 3 * 3600 + 900;      // a sample older than this is not part of the 3 hours

    // first usable pressure sample (Pa) from one end of the last 3 hours, or null
    function edge(order as SensorHistory.Order) as Float? {
        var it = SensorHistory.getPressureHistory({:period => new Time.Duration(3 * 3600), :order => order});
        if (it == null) { return null; }
        var limit = Time.now().value() - EDGE_S;
        for (var i = 0; i < EDGE_TRIES; i++) {
            var s = it.next();
            if (s == null) { return null; }
            // "when" is checked in case a watch hands out more than the period asked for
            if (s.data != null && s.when != null && s.when.value() >= limit) { return s.data as Float; }
        }
        return null;
    }
}
