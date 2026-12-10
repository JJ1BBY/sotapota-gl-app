import Toybox.Application;
import Toybox.Lang;

// The last looked-up place, kept in Application.Storage (app and watch face each have their own).
// The lookups run one per call of the watch into the app (the watchdog; see GridView.refresh), so
// without this the summit and park rows appear a moment after the rest every time the app or the
// watch face starts. With it they are there at once when the position is still the same; the lookups
// run again all the same and replace what is shown, so data from an older version never stays.
module PlaceCache {
    const KEY = "place";
    const NEAR_M = 20.0d;
    // Up to here the stored summit and park are still shown until the new lookups replace them a
    // moment later: the watch face reads a position that the app's GPS has just moved by some tens
    // of metres indoors, and rows that come one after the other look slow. The nearest summit and
    // park are almost always the same ones; their distances may be off by this much for a second.
    const FAR_M = 300.0d;

    // nearest() result -> something Storage takes (no null inside), and back
    function pack(r as Array?) as Array {
        if (r == null) { return []; }
        var c = r.slice(0, 6);
        c.add(r[6] == null ? false : r[6]);
        return c;
    }

    function unpack(c as Array) as Array? {
        if (c.size() < 7) { return null; }
        var r = c.slice(0, 6);
        r.add(c[6] instanceof Number ? c[6] : null);
        return r;
    }

    function save(lat as Double, lon as Double, muni as Array<String>, border as Boolean,
                  sota as Array?, pota as Array?) as Void {
        try {
            Storage.setValue(KEY, [lat, lon, muni[0], muni[1], border, pack(sota), pack(pota)] as Array<Storage.ValueType>);
        } catch (e) {
            // a full storage only costs the quick start
        }
    }

    // [muni (Array<String>), border, sota, pota, within 20 m (Boolean)] when the stored place is within
    // 300 m, else null
    function load(lat as Double, lon as Double) as Array? {
        var v = Storage.getValue(KEY);
        if (!(v instanceof Array) || v.size() != 7 || !(v[0] instanceof Double) || !(v[1] instanceof Double)
            || !(v[2] instanceof String) || !(v[3] instanceof String) || !(v[4] instanceof Boolean)
            || !(v[5] instanceof Array) || !(v[6] instanceof Array)) {
            return null;
        }
        var d = GeoData.distance(lat, lon, v[0] as Double, v[1] as Double);
        if (d >= FAR_M) { return null; }
        return [[v[2] as String, v[3] as String], v[4], unpack(v[5] as Array), unpack(v[6] as Array), d < NEAR_M];
    }
}
