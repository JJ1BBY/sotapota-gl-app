import Toybox.Activity;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.Time;

// Telemetry for test builds (telemetry.jungle; normal builds leave it out): every location event
// the app receives, and the sensors once a minute, so one run answers several questions (GPS on/off
// pattern, GPS and barometric altitude, the altitude correction, battery, accuracy, moving).
// Lines go to System.println: on the watch, to GARMIN/APPS/LOGS/GridApp.TXT when that file exists.
// The watch keeps that file and one older part (.BAK), about 5 KB each, so the log counts what it
// writes and stops at BUDGET bytes: nothing is overwritten. Do not reopen the app during a run.
//   H,<unix t>,<part number>,<version>                    app opened
//   F,<lat>,<lon>                                          first position: origin of dN / dE
//   <s>,<q>,<dN>,<dE>,<galt>,<balt>,<age>,<spd>,<hdg>      a location event, s since H:
//       q quality 0..4; dN, dE metres north / east of F; galt GPS altitude m; balt watch
//       (barometric) altitude m; age s since the fix was taken; spd speed 0.1 m/s; hdg heading deg
//   <s>,S,<bat>,<sun>,<chg>,<amb>,<msl>,<balt>,<off>,<ok>,<ev>   every STATUS_S:
//       bat %, sun solar intensity %, chg charging, amb / msl ambient / sea-level pressure 0.1 hPa,
//       off the summit altitude correction m (empty: none), ok 1 if it holds now,
//       ev location events since the previous S line
//   <s>,C,...   app closed (same fields as S);   <s>,END   budget used up
// Thinning: at most one event line per EVERY_S seconds; quality changes are always written. At rest the watch delivers about 20 events every 2
// minutes (2026-12-08), so EVERY_S 2 lasts about 40 minutes; while moving (an event every second)
// raise it (5: about 15 minutes).
(:telemetry)
module Telemetry {
    const VERSION = "1.0.2+summitfix";
    const BUDGET = 9000;
    const STATUS_S = 60;
    const EVERY_S = 2;

    var _t0 as Number = 0;
    var _bytes as Number = 0;
    var _done as Boolean = false;
    var _lat0 as Double? = null;
    var _lon0 as Double = 0.0d;
    var _cos0 as Double = 1.0d;
    var _ev as Number = 0;
    var _statusAt as Number = 0;
    var _lastAt as Number = -1000;
    var _lastQ as Number = -1;

    function s() as Number {
        return Time.now().value() - _t0;
    }

    function open() as Void {
        _t0 = Time.now().value();
        _bytes = 0;
        _done = false;
        _lat0 = null;
        _ev = 0;
        _statusAt = 0;
        _lastAt = -1000;
        _lastQ = -1;
        var ds = System.getDeviceSettings();
        out("H," + _t0.toString() + "," + ds.partNumber + "," + VERSION);
    }

    function pos(info as Position.Info) as Void {
        _ev++;
        var q = info.accuracy;
        var t = s();
        if (EVERY_S > 1 && q == _lastQ && t - _lastAt < EVERY_S) { return; }
        _lastAt = t;
        _lastQ = q;
        var dn = "";
        var de = "";
        if (info.position != null) {
            var d = (info.position as Position.Location).toDegrees();
            var lat = (d[0] as Numeric).toDouble();
            var lon = (d[1] as Numeric).toDouble();
            if (_lat0 == null) {
                _lat0 = lat;
                _lon0 = lon;
                _cos0 = Math.cos(lat * Math.PI / 180.0d).toDouble();
                out("F," + lat.format("%.6f") + "," + lon.format("%.6f"));
            }
            dn = round((lat - (_lat0 as Double)) * 111320.0d).toString();
            de = round((lon - _lon0) * 111320.0d * _cos0).toString();
        }
        var galt = info.altitude != null ? round((info.altitude as Float).toDouble()).toString() : "";
        var age = info.when != null ? (Time.now().value() - (info.when as Time.Moment).value()).toString() : "";
        var spd = info.speed != null ? round((info.speed as Float).toDouble() * 10.0d).toString() : "";
        var hdg = "";
        if (info.heading != null) {
            var h = round((info.heading as Float).toDouble() * 180.0d / Math.PI);
            hdg = ((h % 360 + 360) % 360).toString();
        }
        out(t.toString() + "," + q.toString() + "," + dn + "," + de + "," + galt + "," + num(Env.altitude()) + ","
            + age + "," + spd + "," + hdg);
    }

    function tick() as Void {
        var t = s();
        if (t - _statusAt >= STATUS_S) {
            _statusAt = t;
            status("S");
        }
    }

    function close() as Void {
        status("C");
    }

    function status(kind as String) as Void {
        var st = System.getSystemStats();
        var sun = (st has :solarIntensity) && st.solarIntensity != null ? (st.solarIntensity as Number).toString() : "";
        var chg = (st has :charging) && st.charging ? "1" : "0";
        var a = Activity.getActivityInfo();
        var amb = "";
        var msl = "";
        if (a != null) {
            if (a.ambientPressure != null) { amb = round((a.ambientPressure as Float).toDouble() / 10.0d).toString(); }
            if (a.meanSeaLevelPressure != null) { msl = round((a.meanSeaLevelPressure as Float).toDouble() / 10.0d).toString(); }
        }
        var baro = Env.altitude();
        out(s().toString() + "," + kind + "," + st.battery.format("%.2f") + "," + sun + "," + chg + "," + amb + "," + msl
            + "," + num(baro) + "," + num(AltFix.offset()) + "," + (AltFix.ok(baro) ? "1" : "0") + "," + _ev.toString());
        _ev = 0;
    }

    function num(v as Number?) as String {
        return v == null ? "" : (v as Number).toString();
    }

    function round(v as Double) as Number {
        return (v >= 0.0d ? v + 0.5d : v - 0.5d).toNumber();
    }

    // counts CR LF too; the last line that fits is followed by END
    function out(line as String) as Void {
        if (_done) { return; }
        if (_bytes + line.length() + 2 > BUDGET - 12) {
            System.println(s().toString() + ",END");
            _done = true;
            return;
        }
        _bytes += line.length() + 2;
        System.println(line);
    }
}
