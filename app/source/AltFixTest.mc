import Toybox.Lang;
import Toybox.Test;

// Altitude correction at a summit: holds KEEP_S after it was set and within LIFT_M of the
// barometric altitude there; nothing changes without it.
(:test)
function altFixSummit(logger as Test.Logger) as Boolean {
    AltFix._off = null;
    Test.assert(!AltFix.okAt(1067, 1000));
    Test.assertEqualMessage(AltFix.fixAt(1067, 1000) as Number, 1067, "no correction");
    Test.assert(AltFix.fixAt(null, 1000) == null);
    AltFix.setAt(2291, 2350, 1000);                                // on a 2291 m summit, watch says 2350
    Test.assertEqualMessage(AltFix.offset() as Number, -59, "offset");
    Test.assertEqualMessage(AltFix.fixAt(2350, 1000) as Number, 2291, "at the summit");
    Test.assertEqualMessage(AltFix.fixAt(2330, 1600) as Number, 2271, "20 m down: 20 m below the summit");
    Test.assert(AltFix.okAt(2350 - 299, 1000));
    Test.assert(!AltFix.okAt(2350 - 300, 1000));                   // 300 m lower: no longer
    Test.assert(!AltFix.okAt(2350 + 300, 1000));                   // also higher
    Test.assertEqualMessage(AltFix.fixAt(2000, 1000) as Number, 2000, "beyond the limit: as it is");
    Test.assert(AltFix.okAt(2350, 1000 + 10799));
    Test.assert(!AltFix.okAt(2350, 1000 + 10800));                 // 3 hours after it was set
    AltFix._off = null;
    return true;
}
