import Toybox.Activity;
import Toybox.Application;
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

    const TREND_S = 3 * 3600;           // the trend looks back this far
    const TREND_MIN_S = 1800;           // no trend from less history than this (after a restart of the watch)
    const TREND_SCAN = 300;             // at most this many samples are read

    // +1 rising, -1 falling, 0 steady over the last 3 hours (pressure history), null if unknown.
    // The history is read every 5 minutes, and only when `free` is true: the caller passes false when
    // it has already done other long work in the same call (a real Instinct 2X stopped the app and the
    // watch face with "Watchdog Tripped Error - Code Executed Too Long", 2026-12-09/10, when the place
    // lookups and this loop ran in one onUpdate). Until then the last result is returned.
    // The last result is also kept in storage ("trend": [value, epoch seconds]) and shown from the
    // start when it is younger than TREND_KEEP_S, so the arrow does not appear late.
    function trend(free as Boolean) as Number? {
        var now = System.getTimer();
        var clock = Time.now().value();
        if (!_seeded) {
            _seeded = true;
            var v = Storage.getValue("trend");
            if (v instanceof Array && v.size() == 2 && v[0] instanceof Number && v[1] instanceof Number) {
                _savedAt = v[1] as Number;
                if (clock - _savedAt < TREND_KEEP_S && clock >= _savedAt) { _trend = v[0] as Number; }
            }
        }
        if (!free || now - _trendAt < TREND_EVERY_MS) { return _trend; }
        _trendAt = now;
        var shown = _trend;
        _trend = readTrend(clock);
        // stored when it changed, and now and then so that it stays young (not every 5 minutes)
        if (_trend == null) {
            if (shown != null) { Storage.deleteValue("trend"); }
        } else if (_trend != shown || clock - _savedAt > TREND_KEEP_S / 2) {
            _savedAt = clock;
            try { Storage.setValue("trend", [_trend as Number, clock] as Array<Storage.ValueType>); } catch (e) {}
        }
        return _trend;
    }

    const TREND_KEEP_S = 1800;
    var _seeded as Boolean = false;
    var _savedAt as Number = 0;

    function readTrend(clock as Number) as Number? {
        if (!(Toybox has :SensorHistory) || !(SensorHistory has :getPressureHistory)) { return null; }
        var it = SensorHistory.getPressureHistory({:period => new Time.Duration(TREND_S),
                                                   :order => SensorHistory.ORDER_NEWEST_FIRST});
        if (it == null) { return null; }
        // from the newest sample back to 3 hours ago; samples without a value are skipped, and the
        // number of samples read is limited whatever the watch hands out
        var limit = clock - TREND_S - 300;
        var newest = null;
        var oldest = null;
        var tNew = 0;
        var tOld = 0;
        for (var i = 0; i < TREND_SCAN; i++) {
            var s = it.next();
            if (s == null) { break; }
            if (s.data == null || s.when == null) { continue; }
            var t = s.when.value();
            if (t < limit) { break; }
            if (newest == null) { newest = s.data; tNew = t; }
            oldest = s.data;
            tOld = t;
        }
        if (oldest == null || newest == null || tNew - tOld < TREND_MIN_S) { return null; }
        var d = ((newest as Float) - (oldest as Float)) / 100.0d;
        return d >= TREND_HPA ? 1 : d <= -TREND_HPA ? -1 : 0;
    }
}
