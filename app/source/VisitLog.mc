import Toybox.Application;
import Toybox.Lang;
import Toybox.Math;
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
        var f = first();
        var n = next();
        var no = n - 1;
        var c = [];
        if (n > f) {
            if (_curNo != no) { _cur = chunk(no); _curNo = no; }
            c = _cur as Array;
        }
        if (n <= f || c.size() >= CHUNK) {   // empty log, or the newest chunk is full
            no = n;
            c = [];
            Storage.setValue("L_next", n + 1);
            if (n + 1 - f > MAX_CHUNKS) { drop(); }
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

    // Clearing keeps the numbering going (entries are numbered for sending; see seq), so a
    // receiver that already has entries 0..k never mistakes new ones for old ones.
    function clear() as Void {
        var n = next();
        for (var i = first(); i < n; i++) { Storage.deleteValue("L" + i.toString()); }
        Storage.setValue("L_first", n);
        _cur = null;
        _curNo = -1;
        _last = [null, null, null];
        _lastT = [0, 0, 0];
    }

    // --- sending: every entry has a number, seq = chunk number * CHUNK + position ---
    // "L_sent" = the seq after the last one the receiver confirmed; "L_id" tells this log
    // apart from an earlier one (after the app is reinstalled the numbering starts again).

    function id() as String {
        var v = Storage.getValue("L_id");
        if (v == null) {
            v = Time.now().value().format("%x") + (Math.rand() & 0xffff).format("%04x");
            Storage.setValue("L_id", v);
        }
        return v as String;
    }

    function endSeq() as Number {
        var n = next();
        if (n <= first()) { return n * CHUNK; }
        return (n - 1) * CHUNK + chunk(n - 1).size();
    }

    function sentSeq() as Number {
        var v = Storage.getValue("L_sent");
        var s = v == null ? 0 : v as Number;
        var lo = first() * CHUNK;
        return s < lo ? lo : s;
    }

    function unsent() as Number {
        var u = endSeq() - sentSeq();
        return u < 0 ? 0 : u;
    }

    // the next unsent entries, all from one chunk: [seq of the first, [[seq, time, kind, text], ...]]
    function batch() as Array? {
        var s = sentSeq();
        if (s >= endSeq()) { return null; }
        var no = s / CHUNK;
        var c = chunk(no);
        var out = [];
        for (var i = s % CHUNK; i < c.size(); i++) {
            var e = c[i] as Array;
            out.add([no * CHUNK + i, e[0], e[1], e[2]]);
        }
        if (out.size() == 0) {                 // a chunk shorter than CHUNK: skip to the next
            Storage.setValue("L_sent", (no + 1) * CHUNK);
            return batch();
        }
        return [s, out];
    }

    function markSent(upTo as Number) as Void {
        if (upTo > sentSeq()) { Storage.setValue("L_sent", upTo); }
    }
}
