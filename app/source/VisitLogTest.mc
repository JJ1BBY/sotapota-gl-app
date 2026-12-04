import Toybox.Lang;
import Toybox.Test;

function logText(i as Number) as String {
    var e = VisitLog.entry(i);
    return e == null ? "" : e[2] as String;
}

// Visit log: order, repeat rules, chunk boundaries and the size cap.
(:test)
function visitLogBasics(logger as Test.Logger) as Boolean {
    VisitLog.clear();
    VisitLog.muni("JCC 100101");
    VisitLog.muni("JCC 100101");                      // same municipality: not again
    VisitLog.muni("--");                              // no data: never
    VisitLog.place(VisitLog.KIND_SOTA, "JA/KN-022");
    VisitLog.place(VisitLog.KIND_SOTA, "JA/KN-022");  // within 30 minutes: not again
    VisitLog.place(VisitLog.KIND_POTA, "JP-2038");
    VisitLog.muni("JCC 100102");
    Test.assertEqualMessage(VisitLog.count(), 4, "count");
    Test.assertEqualMessage(logText(0), "JCC 100102", "newest first");
    Test.assertEqualMessage(logText(3), "JCC 100101", "oldest last");
    Test.assert(VisitLog.entry(4) == null);
    VisitLog.clear();
    Test.assertEqualMessage(VisitLog.count(), 0, "cleared");
    return true;
}

(:test)
function visitLogChunksAndCap(logger as Test.Logger) as Boolean {
    VisitLog.clear();
    var total = VisitLog.CHUNK * VisitLog.MAX_CHUNKS + 7;
    for (var i = 0; i < total; i++) { VisitLog.muni("JCC " + i.toString()); }
    var n = VisitLog.count();
    logger.debug("count after " + total.toString() + " adds: " + n.toString());
    Test.assert(n <= VisitLog.CHUNK * VisitLog.MAX_CHUNKS);
    Test.assert(n > VisitLog.CHUNK * (VisitLog.MAX_CHUNKS - 1));
    Test.assertEqualMessage(logText(0), "JCC " + (total - 1).toString(), "newest");
    Test.assertEqualMessage(logText(VisitLog.CHUNK), "JCC " + (total - 1 - VisitLog.CHUNK).toString(), "across chunks");
    Test.assertEqualMessage(logText(n - 1), "JCC " + (total - n).toString(), "oldest kept");
    VisitLog.clear();
    return true;
}

(:test)
function visitLogSending(logger as Test.Logger) as Boolean {
    VisitLog.clear();
    var base = VisitLog.endSeq();
    VisitLog.markSent(base);
    Test.assertEqualMessage(VisitLog.unsent(), 0, "nothing to send");
    for (var i = 0; i < VisitLog.CHUNK + 3; i++) { VisitLog.muni("JCC " + i.toString()); }
    Test.assertEqualMessage(VisitLog.unsent(), VisitLog.CHUNK + 3, "unsent");
    var sent = 0;
    var guard = 0;
    var b = VisitLog.batch();
    while (b != null && guard < 10) {
        var es = b[1] as Array;
        Test.assertEqualMessage((es[0] as Array)[0] as Number, b[0] as Number, "first seq of the batch");
        sent += es.size();
        VisitLog.markSent((b[0] as Number) + es.size());
        b = VisitLog.batch();
        guard++;
    }
    Test.assertEqualMessage(sent, VisitLog.CHUNK + 3, "all sent in batches");
    Test.assertEqualMessage(VisitLog.unsent(), 0, "none left");
    // clearing keeps the numbering: new entries get higher numbers than any sent one
    var end = VisitLog.endSeq();
    VisitLog.clear();
    VisitLog.muni("JCC 999999");
    var nb = VisitLog.batch() as Array;
    Test.assert((nb[0] as Number) >= end);
    Test.assertEqualMessage(VisitLog.unsent(), 1, "one new");
    Test.assertEqualMessage(VisitLog.count(), 1, "count after clear");
    VisitLog.clear();
    return true;
}
