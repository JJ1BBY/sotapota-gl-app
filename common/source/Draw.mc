import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;

// Small vector icons for the 1-bit screen.
module Draw {

    // filled mountain (SOTA), s = width
    function mountain(dc as Graphics.Dc, x as Number, y as Number, s as Number) as Void {
        var h = s * 3 / 4;
        dc.fillPolygon([[x, y + h], [x + s * 2 / 5, y], [x + s * 3 / 5, y + h / 3], [x + s * 7 / 10, y + h / 5],
                        [x + s, y + h]]);
    }

    // tree (POTA): triangle crown and trunk, s = width
    function tree(dc as Graphics.Dc, x as Number, y as Number, s as Number) as Void {
        var h = s;
        var c = x + s / 2;
        dc.fillPolygon([[c, y], [x + s * 4 / 5, y + h * 2 / 5], [x + s / 5, y + h * 2 / 5]]);
        dc.fillPolygon([[c, y + h / 5], [x + s, y + h * 3 / 4], [x, y + h * 3 / 4]]);
        dc.fillRectangle(c - 1, y + h * 3 / 4, 3, h / 4 + 1);
    }

    // arrow pointing at bearing deg (0 = up), centred on (cx, cy), length 2r
    function arrow(dc as Graphics.Dc, cx as Number, cy as Number, r as Number, deg as Double) as Void {
        var a = Math.toRadians(deg);
        var pts = [[0.0d, -1.0d], [0.62d, 0.8d], [0.0d, 0.35d], [-0.62d, 0.8d]];
        var poly = [];
        var s = Math.sin(a);
        var c = Math.cos(a);
        for (var i = 0; i < pts.size(); i++) {
            var px = pts[i][0] as Double;
            var py = pts[i][1] as Double;
            poly.add([cx + ((px * c - py * s) * r).toNumber(), cy + ((px * s + py * c) * r).toNumber()]);
        }
        dc.fillPolygon(poly);
    }

    // pressure trend as a stemmed arrow centred on (x, y): +1 up, -1 down, 0 right (steady)
    function trend(dc as Graphics.Dc, x as Number, y as Number, dir as Number) as Void {
        if (dir == 0) {
            dc.fillRectangle(x - 6, y - 1, 8, 2);
            dc.fillPolygon([[x + 6, y], [x + 1, y - 5], [x + 1, y + 5]]);
            return;
        }
        var s = dir > 0 ? -1 : 1;           // screen y grows downwards
        dc.fillRectangle(x - 1, y - 6, 2, 12);
        dc.fillPolygon([[x, y + s * 7], [x - 5, y + s * 2], [x + 5, y + s * 2]]);
    }

    // dotted horizontal line
    function dots(dc as Graphics.Dc, x1 as Number, x2 as Number, y as Number) as Void {
        for (var x = x1; x <= x2; x += 3) { dc.drawPoint(x, y); }
    }
}
