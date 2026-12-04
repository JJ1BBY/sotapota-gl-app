import Toybox.Application;
import Toybox.Lang;
import Toybox.Time;

// Visit log kept on the watch (Application.Storage): when the wearer entered a JCC/JCG
// municipality, a SOTA activation zone (barometric guide) or came near a POTA park point.
// Entries are [epoch seconds, kind, text], stored in chunks of CHUNK entries under keys
// "L<n>"; "L_first" / "L_next" are the oldest and the next chunk numbers.
module VisitLog {
    const KIND_MUNI = 0;
    const KIND_SOTA = 1;
    const KIND_POTA = 2;

    const CHUNK = 50;
    const MAX_CHUNKS = 20;              // at most 1000 entries; the oldest chunk is dropped
    const REPEAT_S = 1800;              // the same summit / park again only after 30 minutes
    const POTA_NEAR_M = 300.0d;         // "at the park": within this distance of its point

    var _cur as Array? = null;          // newest chunk, cached
    var _curNo as Number = -1;
    var _last as Array = [null, null, null];    // last text logged per kind
    var _lastT as Array = [0, 0, 0];             // and when

    function first() as Number {
        var v = Storage.getValue("L_first");
        return v == null ? 0 : v as Number;
    }

    function next() as Number {
        var v = Storage.getValue("L_next");
        return v == null ? 0 : v as Number;
    }

    function chunk(n as Number) as Array {
        if (n == _curNo && _cur != null) { return _cur as Array; }
        var v = Storage.getValue("L" + n.toString());
        return v == null ? [] : v as Array;
    }

    // newest entry of the log (to resume the "last logged" state after restart)
    function restore() as Void {
        var n = next() - 1;
        if (n < first()) { return; }
        var c = chunk(n);
        for (var i = c.size() - 1; i >= 0; i--) {
            var e = c[i] as Array;
            var k = e[1] as Number;
            if (_last[k] == null) {
                _last[k] = e[2];
                _lastT[k] = e[0];
            }
        }
    }

    // municipality: logged whenever it differs from the last logged one
    function muni(text as String) as Void {
        if (text.equals("") || text.equals("--")) { return; }
        if (_last[KIND_MUNI] != null && text.equals(_last[KIND_MUNI] as String)) { return; }
        add(KIND_MUNI, text);
    }

    // summit / park: logged on entering; the same one again only after REPEAT_S
    function place(kind as Number, ref as String) as Void {
        var now = Time.now().value();
        if (_last[kind] != null && ref.equals(_last[kind] as String) && now - (_lastT[kind] as Number) < REPEAT_S) {
            _lastT[kind] = now;        // still there: keep pushing the repeat window
            return;
        }
        add(kind, ref);
    }

    function add(kind as Number, text as String) as Void {
        var now = Time.now().value();
        _last[kind] = text;
        _lastT[kind] = now;
        var n = next();
        if (n == 0) { n = 1; Storage.setValue("L_next", 1); Storage.setValue("L_first", 0); }
        var no = n - 1;
        if (_curNo != no) { _cur = chunk(no); _curNo = no; }
        var c = _cur as Array;
        if (c.size() >= CHUNK) {
            no = n;
            c = [];
            Storage.setValue("L_next", n + 1);
            if (n + 1 - first() > MAX_CHUNKS) { drop(); }
        }
        c.add([now, kind, text]);
        try {
            Storage.setValue("L" + no.toString(), c as Array<Storage.ValueType>);
        } catch (e instanceof Lang.StorageFullException) {
            if (no > first()) {
                drop();
                try { Storage.setValue("L" + no.toString(), c as Array<Storage.ValueType>); } catch (e2) {}
            }
        }
        _cur = c;
        _curNo = no;
    }

    function drop() as Void {
        var f = first();
        Storage.deleteValue("L" + f.toString());
        Storage.setValue("L_first", f + 1);
    }

    function count() as Number {
        var f = first();
        var n = next();
        if (n <= f) { return 0; }
        return (n - 1 - f) * CHUNK + chunk(n - 1).size();
    }

    // i = 0 is the newest entry
    function entry(i as Number) as Array? {
        var f = first();
        var n = next();
        if (n <= f) { return null; }
        var newest = chunk(n - 1);
        if (i < newest.size()) { return newest[newest.size() - 1 - i] as Array; }
        i -= newest.size();
        var no = n - 2 - i / CHUNK;
        if (no < f) { return null; }
        var c = chunk(no);
        var j = c.size() - 1 - i % CHUNK;
        return j < 0 ? null : c[j] as Array;
    }

    function clear() as Void {
        for (var n = first(); n < next(); n++) { Storage.deleteValue("L" + n.toString()); }
        Storage.deleteValue("L_first");
        Storage.deleteValue("L_next");
        _cur = null;
        _curNo = -1;
        _last = [null, null, null];
        _lastT = [0, 0, 0];
    }
}
