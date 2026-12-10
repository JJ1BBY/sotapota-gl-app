import Toybox.Lang;
import Toybox.Test;

// Vectors from tools/maidenhead.py (the Python reference).
(:test)
function gridMatchesReference(logger as Test.Logger) as Boolean {
    var v = [
        [35.681236d, 139.767125d, "PM95vq23"],
        [35.360556d, 138.727778d, "PM95ii76"],
        [43.068661d, 141.350755d, "QN03qb26"],
        [26.212401d, 127.680932d, "PL36uf10"],
        [51.4775d, -0.0014d, "IO91xl94"],
        [-33.856784d, 151.215297d, "QF56od54"],
        [-12.046374d, -77.042793d, "FH17lw48"],
        [0.01d, 0.01d, "JJ00aa12"],
        [89.99d, -179.99d, "AR09ax17"],
        [-89.99d, 179.99d, "RA90xa82"],
        [41.714775d, -72.72726d, "FN31pr"],
        [90.0d, 180.0d, "RR99"],
        [-90.0d, -180.0d, "AA00"]
    ];
    var ok = true;
    for (var i = 0; i < v.size(); i++) {
        var want = v[i][2] as String;
        var got = Grid.locator(v[i][0] as Double, v[i][1] as Double, want.length() / 2);
        if (!got.equals(want)) {
            logger.error("case " + i + ": got " + got + " want " + want);
            ok = false;
        }
    }
    return ok;
}

// what a watch without a position reports must not be shown as a place
(:test)
function gridValidPosition(logger as Test.Logger) as Boolean {
    var v = [
        [35.681236d, 139.767125d, true],
        [-33.856784d, 151.215297d, true],
        [45.5d, -179.99d, true],
        [0.0d, 139.0d, true],
        [0.0d, 0.0d, false],
        [180.0d, 180.0d, false],
        [179.99999992d, 179.99999992d, false],
        [90.0d, 179.99999992d, false],
        [35.0d, 180.0d, false],
        [-180.0d, -180.0d, false]
    ];
    var ok = true;
    for (var i = 0; i < v.size(); i++) {
        if (Grid.valid(v[i][0] as Double, v[i][1] as Double) != (v[i][2] as Boolean)) {
            logger.error("case " + i);
            ok = false;
        }
    }
    return ok;
}
