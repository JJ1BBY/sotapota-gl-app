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
        var it = SensorHistory.getPressureHistory({:period => new Time.Duration(3 * 3600),
                                                   :order => SensorHistory.ORDER_OLDEST_FIRST});
        if (it == null) { return null; }
        var first = it.next();
        var oldest = null;
        var newest = null;
        while (first != null) {
            if (first.data != null) {
                if (oldest == null) { oldest = first.data; }
                newest = first.data;
            }
            first = it.next();
        }
        if (oldest == null || newest == null) { return null; }
        var d = ((newest as Float) - (oldest as Float)) / 100.0d;
        _trend = d >= TREND_HPA ? 1 : d <= -TREND_HPA ? -1 : 0;
        return _trend;
    }
}
