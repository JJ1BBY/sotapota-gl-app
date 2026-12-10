import Toybox.Lang;
import Toybox.Math;

// Maidenhead grid locator and coordinate text, shared by the app and the watch face.
module Grid {

    // pairs: 1 = "PM", 2 = "PM95", 3 = "PM95vq", 4 = "PM95vq23"
    function locator(lat as Double, lon as Double, pairs as Number) as String {
        var x = lon + 180.0d;
        var y = lat + 90.0d;
        if (x < 0.0d) { x = 0.0d; }
        if (x >= 360.0d) { x = 360.0d - 1.0e-9; }
        if (y < 0.0d) { y = 0.0d; }
        if (y >= 180.0d) { y = 180.0d - 1.0e-9; }

        var a = Math.floor(x / 20.0d).toNumber();
        var b = Math.floor(y / 10.0d).toNumber();
        var s = (65 + a).toChar().toString() + (65 + b).toChar().toString();
        x -= a * 20.0d;
        y -= b * 10.0d;
        if (pairs >= 2) {
            a = Math.floor(x / 2.0d).toNumber();
            b = Math.floor(y).toNumber();
            s += a.toString() + b.toString();
            x -= a * 2.0d;
            y -= b;
        }
        if (pairs >= 3) {
            a = Math.floor(x * 12.0d).toNumber();
            b = Math.floor(y * 24.0d).toNumber();
            s += (97 + a).toChar().toString() + (97 + b).toChar().toString();
            x -= a / 12.0d;
            y -= b / 24.0d;
        }
        if (pairs >= 4) {
            a = Math.floor(x * 120.0d).toNumber();
            b = Math.floor(y * 240.0d).toNumber();
            s += a.toString() + b.toString();
        }
        return s;
    }

    // false for what a watch reports when it has no position: both 0, or the largest value of its
    // own units (179.99999992 or 180 degrees, seen on a real Instinct 2X as "RR99xx", 2026-12-10),
    // or not a number
    function valid(lat as Double, lon as Double) as Boolean {
        if (lat != lat || lon != lon) { return false; }
        if (lat == 0.0d && lon == 0.0d) { return false; }
        return lat.abs() <= 90.0d && lon.abs() < 179.9999d;
    }

    // "N35.68124" / "E139.76713"
    function latText(lat as Double) as String {
        return (lat < 0 ? "S" : "N") + lat.abs().format("%.5f");
    }

    function lonText(lon as Double) as String {
        return (lon < 0 ? "W" : "E") + lon.abs().format("%.5f");
    }
}
