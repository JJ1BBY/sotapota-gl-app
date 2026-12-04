import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

// Three one-screen designs, chosen at build time by annotation (designA / designB / designC).
// m: :grid (6 chars), :quality (0..4), :jcc ("JCC 100101"), :name, :border, :sota, :pota
//    (:sota / :pota = [ref, distance m, bearing deg, extra] or null)
module Screen {

    (:detail)
    // --- detail page of the nearest SOTA summit (kind 1) or POTA park (kind 2) ---
    // r = [ref, distance m, bearing deg, extra ("1415m 8pt"), ...] or null; page = 1 or 2
    function detail(dc as Graphics.Dc, kind as Number, r as Array?, name as String, page as Number, alt as Number?) as Void {
        var s = sub();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        var sota = kind == GeoData.KIND_SOTA;
        if (sota) { Draw.mountain(dc, 12, 20, 20); } else { Draw.tree(dc, 13, 16, 18); }   // clear of the cut corner
        dc.drawText(38, 16, Graphics.FONT_XTINY, sota ? "SOTA" : "POTA", Graphics.TEXT_JUSTIFY_LEFT);
        pageDots(dc, page);
        if (r == null) {
            dc.drawText(dc.getWidth() / 2, 80, Graphics.FONT_SMALL, "none nearby", Graphics.TEXT_JUSTIFY_CENTER);
            return;
        }
        var ref = r[0] as String;
        dc.drawText(8, 38, Graphics.FONT_SMALL, dc.getTextWidthInPixels(ref, Graphics.FONT_SMALL) > 98 ? shortRef(ref) : ref,
                    Graphics.TEXT_JUSTIFY_LEFT);

        // subwindow: arrow and distance, as on the summary
        // the 52 px window (Instinct E 40mm): a smaller arrow and the distance 3 rows higher, where
        // the ring leaves room for "163km"
        var sm = s[2] < 30;
        Draw.arrow(dc, s[0], s[1] - (sm ? 9 : 10), sm ? 10 : 13, r[2] as Double);
        // the short form ("44km", as on the summary): "44.3km" fills the 62 px window to its ring
        dc.drawText(s[0], s[1] + (sm ? -2 : 1), Graphics.FONT_XTINY, shortDist(r[1] as Double), Graphics.TEXT_JUSTIFY_CENTER);

        dc.fillRectangle(6, 67, dc.getWidth() - 12, 2);
        var extra = r[3] as String;
        var withExtra = sota && extra.length() > 0;
        // name: up to 2 lines (SOTA, with height and points below) or 3 lines (POTA)
        var lines = withExtra ? 2 : 3;
        var lh = 22;
        var w = dc.getWidth();
        var wrapped = wrap(dc, abbrev(name), Graphics.FONT_SMALL, w - 26, lines);
        for (var i = 0; i < wrapped.size(); i++) {
            dc.drawText(w / 2 + 4, 70 + i * lh, Graphics.FONT_SMALL, wrapped[i], Graphics.TEXT_JUSTIFY_CENTER);
        }
        if (withExtra) {
            var az = azState(r, alt);
            var ey = 70 + 2 * lh + 2;
            if (az == null) {
                dc.drawText(w / 2, ey, Graphics.FONT_XTINY, extra, Graphics.TEXT_JUSTIFY_CENTER);
            } else {
                // summit height and points on the left, activation zone on the right
                dc.drawText(16, ey, Graphics.FONT_XTINY, extra, Graphics.TEXT_JUSTIFY_LEFT);
                if (az[0] == true) {
                    tag(dc, w - 16, ey, "IN AZ");
                } else {
                    // metres still to climb into the zone: up arrow and the number
                    var t = (az[1] as Number).toString() + "m";
                    dc.drawText(w - 14, ey, Graphics.FONT_XTINY, t, Graphics.TEXT_JUSTIFY_RIGHT);
                    Draw.trend(dc, w - 14 - dc.getTextWidthInPixels(t, Graphics.FONT_XTINY) - 8, ey + 12, 1);
                }
            }
        }
        var b = r[2] as Double;
        // bottom line: bearing on the left, the time on the right (distance is in the subwindow)
        dc.drawText(26, 143, Graphics.FONT_XTINY, GeoData.compass(b) + " " + b.format("%d") + "°",
                    Graphics.TEXT_JUSTIFY_LEFT);
        // measured: at rows 149..161 the cut corner leaves columns up to 153 visible
        // on the 166 screen: rows 149..161 leave columns up to 147 (measured the same way)
        dc.drawText(small(dc) ? 144 : 150, 143, Graphics.FONT_XTINY, timeText(), Graphics.TEXT_JUSTIFY_RIGHT);
    }

    (:detail)
    // greedy word wrap into at most `lines` lines of width w; the last line ends with "..." if cut
    function wrap(dc as Graphics.Dc, text as String, font as Graphics.FontType, w as Number, lines as Number) as Array<String> {
        var out = [] as Array<String>;
        var rest = text;
        while (rest.length() > 0 && out.size() < lines) {
            var line = "";
            var sp = rest.find(" ");
            while (true) {
                var word = sp == null ? rest : rest.substring(0, sp) as String;
                var cand = line.length() == 0 ? word : line + " " + word;
                if (line.length() > 0 && dc.getTextWidthInPixels(cand, font) > w) { break; }
                line = cand;
                rest = sp == null ? "" : rest.substring(sp + 1, rest.length()) as String;
                if (rest.length() == 0) { break; }
                sp = rest.find(" ");
            }
            if (dc.getTextWidthInPixels(line, font) > w || (out.size() == lines - 1 && rest.length() > 0)) {
                while (line.length() > 1 && dc.getTextWidthInPixels(line + "...", font) > w) {
                    line = line.substring(0, line.length() - 1) as String;
                }
                line = line + "...";
                rest = "";
            }
            out.add(line);
        }
        return out;
    }

    // prefecture name in kanji from the JARL prefecture number (first two digits of a JCC/JCG code),
    // drawn with the small bitmap font common/resources/fonts/pref.fnt (only these kanji)
    const PREFS = "北海道|青森|岩手|秋田|山形|宮城|福島|新潟|長野|東京|神奈川|千葉|埼玉|茨城|栃木|群馬|山梨|静岡|岐阜|愛知|三重|京都|滋賀|奈良|大阪|和歌山|兵庫|富山|福井|石川|岡山|島根|山口|鳥取|広島|香川|徳島|愛媛|高知|福岡|佐賀|長崎|熊本|大分|宮崎|鹿児島|沖縄";
    var _prefFont as Graphics.FontType? = null;

    function prefName(code as String) as String? {
        if (code.length() < 4) { return null; }
        var p = (code.substring(0, 2) as String).toNumber();
        if (p == null || p < 1 || p > 47) { return null; }
        return GeoData.splitField(PREFS, "|", p - 1);
    }

    function prefFont() as Graphics.FontType {
        if (_prefFont == null) { _prefFont = WatchUi.loadResource(Rez.Fonts.pref) as Graphics.FontType; }
        return _prefFont as Graphics.FontType;
    }

    // --- how the JCC/JCG code shows that it may be wrong (near a boundary) ---
    // certQ: "?" in a box (current); certOutline: hollow digits; certLine: dotted underline;
    // certAlt: the second candidate small to the right ("or 100101")
    (:certQ)
    function jccCode(dc as Graphics.Dc, x as Number, y as Number, code as String, border as Boolean, alt2 as String?) as Void {
        dc.drawText(x, y, Graphics.FONT_NUMBER_MILD, code, Graphics.TEXT_JUSTIFY_LEFT);
        if (border) {
            dc.drawRoundedRectangle(136, 72, 26, 18, 4);
            dc.drawText(149, 72, Graphics.FONT_XTINY, "?", Graphics.TEXT_JUSTIFY_CENTER);
        }
    }

    (:certOutline)
    function jccCode(dc as Graphics.Dc, x as Number, y as Number, code as String, border as Boolean, alt2 as String?) as Void {
        // same sign as the grid locator: an inverted band when the municipality is certain,
        // only an outline near a boundary. The first two digits (JARL prefecture number) bold.
        var f = Graphics.FONT_NUMBER_MILD;
        var pre = code.length() > 2 ? code.substring(0, 2) as String : code;
        var rest = code.length() > 2 ? code.substring(2, code.length()) as String : "";
        var xr = x + dc.getTextWidthInPixels(pre, f) + 1;
        var w = xr - x + dc.getTextWidthInPixels(rest, f);
        band(dc, x + JCC_BAND_L, x + w + JCC_BAND_R, JCC_BAND_Y, JCC_BAND_Y + JCC_BAND_H - 1, !border);
        if (!border) { dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT); }
        dc.drawText(x, y, f, pre, Graphics.TEXT_JUSTIFY_LEFT);
        dc.drawText(x + 1, y, f, pre, Graphics.TEXT_JUSTIFY_LEFT);      // second pass: bold
        dc.drawText(xr, y, f, rest, Graphics.TEXT_JUSTIFY_LEFT);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
    }

    // measured on instinct2x: FONT_NUMBER_MILD digits drawn at y cover rows y + 8 .. y + 30.
    // Digits at 63 -> rows 71..93. The band covers rows 68..96: filled, 3 rows around the digits;
    // as an outline (one line at 68 and 96), 2 free rows between the line and the digits.
    const JCC_BAND_Y = 68;
    const JCC_BAND_H = 29;
    // band columns relative to the digits' x and x + width (measured: 2 free columns each side)
    const JCC_BAND_L = -2;
    const JCC_CODE_X = 42;
    const JCC_BAND_R = 2;

    // A band from column x0 to x1 and row y0 to y1 (inclusive) with corners cut by 2 px, filled or
    // as a one-pixel outline. Drawn by hand: drawRoundedRectangle / fillRoundedRectangle on the
    // instinct2x give different shapes (a broken top-right corner, a wider bottom-right).
    function band(dc as Graphics.Dc, x0 as Number, x1 as Number, y0 as Number, y1 as Number, filled as Boolean) as Void {
        if (filled) {
            dc.fillRectangle(x0 + 2, y0, x1 - x0 - 3, 1);
            dc.fillRectangle(x0 + 1, y0 + 1, x1 - x0 - 1, 1);
            dc.fillRectangle(x0, y0 + 2, x1 - x0 + 1, y1 - y0 - 3);
            dc.fillRectangle(x0 + 1, y1 - 1, x1 - x0 - 1, 1);
            dc.fillRectangle(x0 + 2, y1, x1 - x0 - 3, 1);
            return;
        }
        dc.drawLine(x0 + 2, y0, x1 - 1, y0);
        dc.drawLine(x0 + 2, y1, x1 - 1, y1);
        dc.drawLine(x0, y0 + 2, x0, y1 - 1);
        dc.drawLine(x1, y0 + 2, x1, y1 - 1);
        dc.drawPoint(x0 + 1, y0 + 1);
        dc.drawPoint(x1 - 1, y0 + 1);
        dc.drawPoint(x0 + 1, y1 - 1);
        dc.drawPoint(x1 - 1, y1 - 1);
    }

    (:certLine)
    function jccCode(dc as Graphics.Dc, x as Number, y as Number, code as String, border as Boolean, alt2 as String?) as Void {
        dc.drawText(x, y, Graphics.FONT_NUMBER_MILD, code, Graphics.TEXT_JUSTIFY_LEFT);
        if (border) {
            var w = dc.getTextWidthInPixels(code, Graphics.FONT_NUMBER_MILD);
            Draw.dots(dc, x, x + w, y + 33);
            Draw.dots(dc, x + 1, x + w, y + 34);
        }
    }

    (:certAlt)
    function jccCode(dc as Graphics.Dc, x as Number, y as Number, code as String, border as Boolean, alt2 as String?) as Void {
        dc.drawText(x, y, Graphics.FONT_NUMBER_MILD, code, Graphics.TEXT_JUSTIFY_LEFT);
        if (border && alt2 != null) {
            // second candidate in a small inverted tag at the right end of the place-name line
            var t = "/" + alt2;
            var w = dc.getTextWidthInPixels(t, Graphics.FONT_XTINY);
            dc.fillRoundedRectangle(166 - w - 4, y + 26, w + 6, 20, 3);
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
            dc.drawText(166 - w - 1, y + 24, Graphics.FONT_XTINY, t, Graphics.TEXT_JUSTIFY_LEFT);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        }
    }

    function timeText() as String {
        var c = System.getClockTime();
        var h = c.hour;
        if (!System.getDeviceSettings().is24Hour) {
            h = h % 12;
            if (h == 0) { h = 12; }
        }
        return h.format("%d") + ":" + c.min.format("%02d");
    }

    // hours:minutes large in the middle of the round subwindow, weekday and day small above
    function clock(dc as Graphics.Dc, cx as Number, cy as Number) as Void {
        var c = System.getClockTime();
        var h = c.hour;
        if (!System.getDeviceSettings().is24Hour) {
            h = h % 12;
            if (h == 0) { h = 12; }
        }
        if (sub()[2] < 30) {
            // 52 px subwindow: "SAT 5" above the time would touch the ring; the time alone,
            // centred (FONT_MEDIUM drawn at y covers rows y + 7 .. y + 22)
            dc.drawText(cx, cy - 15, Graphics.FONT_MEDIUM, h.format("%d") + ":" + c.min.format("%02d"),
                        Graphics.TEXT_JUSTIFY_CENTER);
            return;
        }
        var d = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        var days = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"];
        dc.drawText(cx, cy - 24, Graphics.FONT_XTINY, days[(d.day_of_week as Number) - 1] + " " + d.day,
                    Graphics.TEXT_JUSTIFY_CENTER);
        dc.drawText(cx, cy - 8, Graphics.FONT_MEDIUM, h.format("%d") + ":" + c.min.format("%02d"),
                    Graphics.TEXT_JUSTIFY_CENTER);
    }

    (:detail)
    // four dots on the left edge: summary, SOTA, POTA, log; the current one filled
    function pageDots(dc as Graphics.Dc, page as Number) as Void {
        for (var i = 0; i < 4; i++) {
            if (i == page) { dc.fillCircle(6, 80 + i * 9, 3); } else { dc.drawCircle(6, 80 + i * 9, 3); }   // 3 px from the edge
        }
    }

    (:detail)
    // shorter words for long park names, applied only when the whole name would not fit
    function abbrev(name as String) as String {
        if (name.length() <= 40) { return name; }
        var pairs = [["Prefectural", "Pref."], ["Prefecture", "Pref."], ["National Park", "NP"],
                     ["Quasi-NP", "QNP"], ["Natural Park", "Nat. Park"], ["Museum", "Mus."]];
        for (var i = 0; i < pairs.size(); i++) {
            var a = pairs[i][0] as String;
            var k = name.find(a);
            while (k != null) {
                name = name.substring(0, k) + (pairs[i][1] as String) + name.substring(k + a.length(), name.length());
                k = name.find(a);
            }
        }
        return name;
    }

    // --- SOTA activation zone: within 25 m (vertical) of the summit ---
    const AZ_DROP_M = 25;
    const AZ_MAX_DIST_M = 3000.0d;     // only judge against a summit this close (avoid far summits)

    // r = nearest SOTA ([.., 6] = summit altitude); alt = barometric altitude
    // -> [in zone (Boolean), metres still to climb (0 when in)] or null when it cannot be judged
    function azState(r as Array?, alt as Number?) as Array? {
        if (r == null || alt == null || r.size() < 7 || r[6] == null) { return null; }
        if ((r[1] as Double) > AZ_MAX_DIST_M) { return null; }
        var below = (r[6] as Number) - alt;            // how far below the summit we are
        if (below <= AZ_DROP_M) { return [true, 0]; }
        return [false, below - AZ_DROP_M];
    }

    // small inverted tag with text, right edge at x
    function tag(dc as Graphics.Dc, xRight as Number, y as Number, text as String) as Void {
        var w = dc.getTextWidthInPixels(text, Graphics.FONT_XTINY);
        dc.fillRoundedRectangle(xRight - w - 6, y + 2, w + 6, 20, 3);
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.drawText(xRight - 3, y, Graphics.FONT_XTINY, text, Graphics.TEXT_JUSTIFY_RIGHT);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
    }

    function sub() as Array<Number> {
        // Instinct Crossover has no subwindow and no getSubscreen()
        var s = (WatchUi has :getSubscreen) ? WatchUi.getSubscreen() : null;
        if (s == null) { return [144, 31, 31]; }
        return [(s.x as Number) + (s.width as Number) / 2, (s.y as Number) + (s.height as Number) / 2,
                (s.width as Number) / 2];
    }

    // Instinct E 40mm: a 166 x 166 screen (176 elsewhere) with a 52 px subwindow (62 elsewhere).
    // The layout keeps the rows of the 176 screen; what sits at the right edge or in the bottom
    // corners moves left by these amounts (measured against the device's screen outline).
    function small(dc as Graphics.Dc) as Boolean { return dc.getWidth() < 170; }
    // right edge for text that is right-aligned in the middle rows: 168 on 176, 158 on 166
    function rightX(dc as Graphics.Dc) as Number { return dc.getWidth() - 8; }

    function code(jcc as String) as Array<String> {
        // "JCC 100101" -> ["JCC", "100101"]
        var sp = jcc.find(" ");
        if (sp == null) { return ["", jcc]; }
        return [jcc.substring(0, sp) as String, jcc.substring(sp + 1, jcc.length()) as String];
    }

    // "JA/KN-022" -> "KN-022"
    function shortRef(ref as String) as String {
        var slash = ref.find("/");
        return slash == null ? ref : ref.substring(slash + 1, ref.length()) as String;
    }

    // fit a place name into w pixels: whole name, then without the city of a ward
    // ("Kitakyushu Yahatahigashi-ku" -> "Yahatahigashi-ku"), then without the suffix, then cut
    function fit(dc as Graphics.Dc, name as String, font as Graphics.FontType, w as Number) as String {
        if (dc.getTextWidthInPixels(name, font) <= w) { return name; }
        var sp = name.find(" ");
        if (sp != null) {
            name = name.substring(sp + 1, name.length()) as String;
            if (dc.getTextWidthInPixels(name, font) <= w) { return name; }
        }
        var dash = name.find("-");
        if (dash != null) {
            name = name.substring(0, dash) as String;
            if (dc.getTextWidthInPixels(name, font) <= w) { return name; }
        }
        while (name.length() > 1 && dc.getTextWidthInPixels(name + ".", font) > w) {
            name = name.substring(0, name.length() - 1) as String;
        }
        return name + ".";
    }

    function shortDist(m as Double) as String {
        return m < 1000.0d ? m.format("%d") + "m" : (m / 1000.0d).format(m < 10000.0d ? "%.1f" : "%d") + "km";
    }

    // --- A: instrument -------------------------------------------------------------------
    // grid big at the top, subwindow = arrow to the nearest summit, JCC in large digits,
    // two rows with icon, reference, distance and a small arrow.
    (:designA)
    function draw(dc as Graphics.Dc, m as Dictionary) as Void {
        var g = m[:grid] as String;
        var s = sub();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        // grid locator in an inverted band (from design B); only an outline while the position
        // is the watch's last known one rather than a GPS fix
        if (m[:last] == true) {
            dc.drawRoundedRectangle(4, 16, 100, 29, 4);
            dc.drawRoundedRectangle(5, 17, 98, 27, 4);
            dc.drawText(54, 16, Graphics.FONT_LARGE, g, Graphics.TEXT_JUSTIFY_CENTER);
        } else {
            dc.fillRoundedRectangle(4, 16, 100, 29, 4);
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
            dc.drawText(54, 16, Graphics.FONT_LARGE, g, Graphics.TEXT_JUSTIFY_CENTER);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        }
        env(dc, m[:alt] as Number?, m[:hpa] as Number?, m[:trend] as Number?);

        var sota = m[:sota] as Array?;
        // subwindow: the time (the SOTA direction is already in the SOTA row)
        clock(dc, s[0], s[1]);

        // one-pixel dots like the line under the name; they stop before the subwindow ring
        Draw.dots(dc, 8, 110, 64);
        var c = code(m[:jcc] as String);
        // label, name and the altitude line share the left edge (x = 6); the band may run under the
        // subwindow ring at its top-right corner, as the grid locator band does
        dc.drawText(6, 72, Graphics.FONT_XTINY, c[0], Graphics.TEXT_JUSTIFY_LEFT);
        jccCode(dc, JCC_CODE_X, 63, c[1], m[:border] as Boolean, m[:alt2] as String?);
        // prefecture in kanji: right of the code when it fits, otherwise at the end of the name line
        var pref = prefName(c[1]);
        var right = rightX(dc);
        var nameW = right - 6;
        if (pref != null) {
            var pf = prefFont();
            var pw = dc.getTextWidthInPixels(pref, pf);
            var codeEnd = JCC_CODE_X + dc.getTextWidthInPixels(c[1], Graphics.FONT_NUMBER_MILD) + JCC_BAND_R + 2;
            if (codeEnd + 4 + pw <= right) {
                dc.drawText(right, 80, pf, pref, Graphics.TEXT_JUSTIFY_RIGHT);
            } else {
                dc.drawText(right, 98, pf, pref, Graphics.TEXT_JUSTIFY_RIGHT);
                nameW = right - 6 - pw - 6;
            }
        }
        // FONT_XTINY drawn at y: ascenders from y + 5, descenders to y + 20.
        // Name at 94 -> rows 99..116: 2 rows below the band and 2 above the dots at 119
        dc.drawText(6, 94, Graphics.FONT_XTINY, fit(dc, m[:name] as String, Graphics.FONT_XTINY, nameW),
                    Graphics.TEXT_JUSTIFY_LEFT);

        // measured: the rows' content starts at y + 3 and ends at y + 19 (left); the AZ tag of the
        // SOTA row covers y + 3 .. y + 22, so the rows are 21 apart to keep 2 rows free around it
        Draw.dots(dc, 8, right, 119);
        row(dc, 119, sota, true, azState(sota, m[:alt] as Number?));
        row(dc, 140, m[:pota] as Array?, false, null);
    }

    (:designA)
    function row(dc as Graphics.Dc, y as Number, r as Array?, mountain as Boolean, az as Array?) as Void {
        if (mountain) { Draw.mountain(dc, 14, y + 3, 16); } else { Draw.tree(dc, 16, y + 1, 14); }
        if (r == null) { return; }
        var ref = r[0] as String;
        if (az != null && az[0] == true) {
            // inside the activation zone: the tag replaces distance and arrow
            dc.drawText(36, y, Graphics.FONT_XTINY, ref, Graphics.TEXT_JUSTIFY_LEFT);
            tag(dc, dc.getWidth() - 10 - rowCut(dc), y + 1, "AZ");     // rows y + 3 .. y + 22: 2 rows below the dots
            return;
        }
        var dist = shortDist(r[1] as Double);
        var dx = ROW_DIST_X - rowCut(dc);
        var room = dx - 36 - dc.getTextWidthInPixels(dist, Graphics.FONT_XTINY) - 5;
        if (dc.getTextWidthInPixels(ref, Graphics.FONT_XTINY) > room) { ref = shortRef(ref); }
        // a park far away ("JP-0150" with "163km"): drop the country prefix, it is always JP- here
        if (!mountain && dc.getTextWidthInPixels(ref, Graphics.FONT_XTINY) > room) {
            var dash = ref.find("-");
            if (dash != null) { ref = ref.substring(dash + 1, ref.length()) as String; }
        }
        dc.drawText(36, y, Graphics.FONT_XTINY, ref, Graphics.TEXT_JUSTIFY_LEFT);
        dc.drawText(dx, y, Graphics.FONT_XTINY, dist, Graphics.TEXT_JUSTIFY_RIGHT);
        Draw.arrow(dc, ROW_ARROW_X - rowCut(dc), y + 9, 7, r[2] as Double);
    }

    // the screen's corner is cut: at the POTA row an arrow centred at 153 keeps 2 px from the edge
    // whatever its direction (measured in the simulator); the distance ends 3 px left of the arrow
    const ROW_ARROW_X = 153;
    const ROW_DIST_X = 143;
    // on the 166 screen the bottom corner is cut further in (row 150: column 157 instead of 163)
    function rowCut(dc as Graphics.Dc) as Number { return small(dc) ? ROW_CUT_SMALL : 0; }
    const ROW_CUT_SMALL = 8;

    // altitude (m) on the left, sea-level pressure (hPa) and its 3-hour trend arrow on the right,
    // in the strip between the grid band and the divider (left of the subwindow)
    (:designA)
    function env(dc as Graphics.Dc, alt as Number?, hpa as Number?, trend as Number?) as Void {
        // measured: rows 47..61, 2 rows below the grid band (ends at row 44)
        dc.drawText(6, 41, Graphics.FONT_XTINY, alt == null ? "--m" : alt + "m", Graphics.TEXT_JUSTIFY_LEFT);
        dc.drawText(93, 41, Graphics.FONT_XTINY, hpa == null ? "----" : hpa.toString(), Graphics.TEXT_JUSTIFY_RIGHT);
        if (trend != null) {
            Draw.trend(dc, 100, 54, trend);       // 3 px left of the subwindow ring
        }
    }

    // --- B: bands --------------------------------------------------------------------------
    // inverted band with the grid, JCC in big digits in the middle, two cells at the bottom.
    (:designB)
    function draw(dc as Graphics.Dc, m as Dictionary) as Void {
        var g = m[:grid] as String;
        var s = sub();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(4, 20, 100, 30, 4);
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.drawText(54, 22, Graphics.FONT_LARGE, g, Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);

        dc.drawText(s[0], s[1] - 22, Graphics.FONT_XTINY, "GPS", Graphics.TEXT_JUSTIFY_CENTER);
        dc.drawText(s[0], s[1] - 6, Graphics.FONT_MEDIUM, ["--", "LK", "1", "2", "3"][m[:quality] as Number] as String,
                    Graphics.TEXT_JUSTIFY_CENTER);

        var c = code(m[:jcc] as String);
        dc.drawText(92, 56, Graphics.FONT_NUMBER_MEDIUM, c[1], Graphics.TEXT_JUSTIFY_CENTER);
        var head = c[0] + "  ";
        var tail = (m[:border] as Boolean) ? " ?" : "";
        var room = 160 - dc.getTextWidthInPixels(head + tail, Graphics.FONT_XTINY);
        dc.drawText(88, 94, Graphics.FONT_XTINY, head + fit(dc, m[:name] as String, Graphics.FONT_XTINY, room) + tail,
                    Graphics.TEXT_JUSTIFY_CENTER);

        dc.fillRectangle(10, 116, 156, 2);
        dc.fillRectangle(87, 120, 2, 36);
        cell(dc, 48, m[:sota] as Array?, true);
        cell(dc, 128, m[:pota] as Array?, false);
    }

    (:designB)
    function cell(dc as Graphics.Dc, cx as Number, r as Array?, mountain as Boolean) as Void {
        if (mountain) { Draw.mountain(dc, cx - 34, 122, 14); } else { Draw.tree(dc, cx - 33, 121, 12); }
        if (r == null) { return; }
        var ref = r[0] as String;
        var slash = ref.find("/");
        if (slash != null) { ref = ref.substring(slash + 1, ref.length()) as String; }
        dc.drawText(cx + 8, 120, Graphics.FONT_XTINY, ref, Graphics.TEXT_JUSTIFY_CENTER);
        dc.drawText(cx - 4, 138, Graphics.FONT_XTINY, shortDist(r[1] as Double), Graphics.TEXT_JUSTIFY_CENTER);
        Draw.arrow(dc, cx + 26, 147, 6, r[2] as Double);
    }

    // --- C: radar --------------------------------------------------------------------------
    // a north-up radar with the nearest summit and park, JCC in the subwindow.
    (:designC)
    function draw(dc as Graphics.Dc, m as Dictionary) as Void {
        var g = m[:grid] as String;
        var s = sub();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(12, 22, Graphics.FONT_LARGE, g, Graphics.TEXT_JUSTIFY_LEFT);

        var c = code(m[:jcc] as String);
        dc.drawText(s[0], s[1] - 22, Graphics.FONT_XTINY, c[0] + ((m[:border] as Boolean) ? "?" : ""),
                    Graphics.TEXT_JUSTIFY_CENTER);
        dc.drawText(s[0], s[1] - 6, Graphics.FONT_SMALL, c[1], Graphics.TEXT_JUSTIFY_CENTER);

        var cx = 66;
        var cy = 102;
        var rr = 38;
        dc.drawCircle(cx, cy, rr);
        dc.drawCircle(cx, cy, rr / 2);
        Draw.dots(dc, cx - rr, cx + rr, cy);
        for (var y = cy - rr; y <= cy + rr; y += 3) { dc.drawPoint(cx, y); }
        dc.fillCircle(cx, cy, 3);
        dc.drawText(cx, cy - rr - 16, Graphics.FONT_XTINY, "N", Graphics.TEXT_JUSTIFY_CENTER);
        blip(dc, cx, cy, rr, m[:sota] as Array?, true);
        blip(dc, cx, cy, rr, m[:pota] as Array?, false);
        dc.drawText(cx - rr, cy + rr - 12, Graphics.FONT_XTINY, "20k", Graphics.TEXT_JUSTIFY_LEFT);

        dc.drawText(88, 146, Graphics.FONT_XTINY, fit(dc, m[:name] as String, Graphics.FONT_XTINY, 120),
                    Graphics.TEXT_JUSTIFY_CENTER);
        legend(dc, 114, 72, m[:sota] as Array?, true);
        legend(dc, 114, 108, m[:pota] as Array?, false);
    }

    (:designC)
    function blip(dc as Graphics.Dc, cx as Number, cy as Number, rr as Number, r as Array?, mountain as Boolean) as Void {
        if (r == null) { return; }
        // square-root scale: 20 km at the edge, farther points sit on the edge
        var d = (r[1] as Double) / 20000.0d;
        var k = d >= 1.0d ? 1.0d : Math.sqrt(d);
        var a = Math.toRadians(r[2] as Double);
        var x = cx + (Math.sin(a) * k * rr).toNumber();
        var y = cy - (Math.cos(a) * k * rr).toNumber();
        if (mountain) { Draw.mountain(dc, x - 6, y - 5, 12); } else { Draw.tree(dc, x - 5, y - 6, 11); }
    }

    (:designC)
    function legend(dc as Graphics.Dc, x as Number, y as Number, r as Array?, mountain as Boolean) as Void {
        if (mountain) { Draw.mountain(dc, x, y + 2, 12); } else { Draw.tree(dc, x + 1, y, 10); }
        if (r == null) { return; }
        var ref = r[0] as String;
        var slash = ref.find("/");
        if (slash != null) { ref = ref.substring(slash + 1, ref.length()) as String; }
        dc.drawText(x + 16, y - 2, Graphics.FONT_XTINY, shortDist(r[1] as Double), Graphics.TEXT_JUSTIFY_LEFT);
        dc.drawText(x, y + 14, Graphics.FONT_XTINY, ref, Graphics.TEXT_JUSTIFY_LEFT);
    }
}
