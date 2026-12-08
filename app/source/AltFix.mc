import Toybox.Application;
import Toybox.Lang;
import Toybox.Time;

// Altitude correction at a summit (app only). The watch's barometric altitude follows climbs and
// descents closely but its absolute value drifts with the weather and an old calibration (60-70 m
// high at the developer's home, 2026-12-08). GPS altitude cannot fix that: it stayed tens of metres
// off for half an hour at a time (1000 m one morning, 1035 m two hours later, for about 996 m).
// A summit's height from the SOTA list is good to a few metres, so on the SOTA page the wearer can
// say "I am on this summit" (MENU) and the app shifts the barometric altitude to that height.
// Elsewhere (a signpost or a map) the watch's own altimeter calibration does the same for the
// whole watch.
// A correction holds while both are true, then the barometric altitude is used as it is again:
//   - less than KEEP_S since it was set: the weather moves the pressure (1-2 hPa in 3 hours is
//     8-16 m);
//   - the barometric altitude within LIFT_M of where it was set: the barometric altitude assumes a
//     standard air temperature, and air 15 C off it makes about 5 % of the climb wrong
//     (300 m -> 15 m, leaving 10 m of the 25 m activation zone for the rest).
// It is kept in Storage, so it also holds after the app is closed and opened again.
module AltFix {
    const KEEP_S = 10800;
    const LIFT_M = 300;
    // not "altFix": test builds of the earlier GPS-based correction stored [offset, time, altitude]
    // there too, and a watch that ran one would start with that offset as if set on a summit
    const KEY = "sumFix";

    var _off as Number? = null;       // metres to add to the barometric altitude
    var _at as Number = 0;            // when it was set
    var _alt as Number = 0;           // barometric altitude when it was set

    // on app start: the stored correction (its limits are checked whenever it is used)
    function start() as Void {
        _off = null;
        var v = Storage.getValue(KEY);
        if (v instanceof Array && v.size() == 3 && v[0] instanceof Number && v[1] instanceof Number
            && v[2] instanceof Number) {
            _off = v[0] as Number;
            _at = v[1] as Number;
            _alt = v[2] as Number;
        }
    }

    // the wearer is at a point of known height (a summit): baro is the barometric altitude now
    function set(known as Number, baro as Number) as Void {
        setAt(known, baro, Time.now().value());
        Storage.setValue(KEY, [_off as Number, _at, _alt] as Array<Storage.ValueType>);
    }

    function setAt(known as Number, baro as Number, t as Number) as Void {
        _off = known - baro;
        _at = t;
        _alt = baro;
    }

    function clear() as Void {
        _off = null;
        Storage.deleteValue(KEY);
    }

    // true when a correction holds for this barometric altitude now
    function ok(alt as Number?) as Boolean {
        return okAt(alt, Time.now().value());
    }

    function okAt(alt as Number?, t as Number) as Boolean {
        return _off != null && alt != null && t - _at < KEEP_S && ((alt as Number) - _alt).abs() < LIFT_M;
    }

    // barometric altitude -> corrected altitude (unchanged when no correction holds)
    function fix(alt as Number?) as Number? {
        return fixAt(alt, Time.now().value());
    }

    function fixAt(alt as Number?, t as Number) as Number? {
        return okAt(alt, t) ? (alt as Number) + (_off as Number) : alt;
    }

    // the correction in metres (for the SOTA page menu and the telemetry), or null
    function offset() as Number? {
        return _off;
    }
}
