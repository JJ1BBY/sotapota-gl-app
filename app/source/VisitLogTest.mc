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
