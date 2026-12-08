import Toybox.Lang;
import Toybox.Math;
import Toybox.StringUtil;
import Toybox.System;
import Toybox.WatchUi;

// Lookups in the generated watch data (tools/watchdata/build_watch.py describes the format):
// the municipality (JCC/JCG) at a position and the nearest SOTA summit / POTA park.
module GeoData {
    const KIND_SOTA = 1;
    const KIND_POTA = 2;
    const MAX_RING = 3;          // search up to 3 tiles away (about 220 km)
    const POINT_CACHE = 9;
    const M_PER_DEG = 111195.0d;

    // points layers of recently used tiles: [code, sota ByteArray, pota ByteArray]
    var _points as Array<Array> = [];
    // municipality layer of one tile (base64 text, decoded piece by piece)
    var _muniCode as Number = -1;
    var _muni as String? = null;
    var _regions as Array<String>? = null;
    var _textChunk as Number = -1;
    var _text as String? = null;

    // decoded rows of the open group of the municipality layer (see muniAt): tile code, group, last
    // decoded row of the group, the symbols of that row, the head of the layer
    var _gCode as Number = -1;
    var _gGroup as Number = -1;
    var _gRow as Number = -1;
    var _gSyms as Array<Number>? = null;
    var _gHead as ByteArray? = null;

    // drop the cached municipality grid (the watch face keeps its memory low between lookups)
    function releaseMuni() as Void {
        _muni = null;
        _muniCode = -1;
        _gCode = -1;
        _gSyms = null;
        _gHead = null;
        _bits = []b;
        _text = null;
        _textChunk = -1;
    }

    // 1st mesh code (p * 100 + u), or -1 outside the range the codes can describe (south of the
    // equator, west of 100E, east of 199E). Without this check, 40E 36N would give 5340 and be read
    // as the Kanto tile.
    function tileCode(lat as Double, lon as Double) as Number {
        var p = Math.floor(lat * 1.5d).toNumber();
        var u = Math.floor(lon).toNumber() - 100;
        if (p < 0 || p > 99 || u < 0 || u > 99) { return -1; }
        return p * 100 + u;
    }

    // n-th field of s split by sep ("" when missing)
    function splitField(s as String, sep as String, n as Number) as String {
        var rest = s;
        for (var i = 0; i < n; i++) {
            var k = rest.find(sep);
            if (k == null) { return ""; }
            rest = rest.substring(k + 1, rest.length()) as String;
        }
        var end = rest.find(sep);
        if (end == null) { return rest; }
        return rest.substring(0, end) as String;
    }

    function u16(b as ByteArray, o as Number) as Number {
        return b[o] | (b[o + 1] << 8);
    }

    function bytes(s as String) as ByteArray {
        if (s.length() == 0) { return []b; }
        return StringUtil.convertEncodedString(s, {
            :fromRepresentation => StringUtil.REPRESENTATION_STRING_BASE64,
            :toRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY
        }) as ByteArray;
    }

    // tile string "<L1:6><L2:6>" + muni_b64 (L1 chars) + sota_b64 (L2) + pota_b64 (rest)
    const HEAD = 12;

    function loadTile(code as Number) as String? {
        var id = Tiles.tile(code);
        return id == null ? null : WatchUi.loadResource(id) as String;
    }

    // [start, end) character range of part (0 grid, 1 sota, 2 pota) in a tile string
    function partRange(t as String, part as Number) as Array<Number> {
        var l1 = (t.substring(0, 6) as String).toNumber() as Number;
        var l2 = (t.substring(6, 12) as String).toNumber() as Number;
        if (part == 0) { return [HEAD, HEAD + l1]; }
        if (part == 1) { return [HEAD + l1, HEAD + l1 + l2]; }
        return [HEAD + l1 + l2, t.length()];
    }

    // bytes [start, start + len) of the base64 text that begins at character off of s and ends at
    // character end, decoding only the 4-character groups that cover them (a whole grid would need 18 KB)
    function slice(s as String, off as Number, end as Number, start as Number, len as Number) as ByteArray {
        var total = (end - off) / 4 * 3;
        if (start + len > total) { len = total - start; }
        if (len <= 0) { return []b; }
        var g0 = start / 3;
        var g1 = (start + len + 2) / 3;
        var b = bytes(s.substring(off + g0 * 4, off + g1 * 4) as String);
        var from = start - g0 * 3;
        var to = from + len;
        if (to > b.size()) { to = b.size(); }
        return b.slice(from, to);
    }

    // bit reader over _bits (MSB first); _bp = bit position
    var _bits as ByteArray = []b;
    var _bp as Number = 0;

    // next n bits (n <= 16) as a number
    function getBits(n as Number) as Number {
        var v = 0;
        var p = _bp;
        while (n > 0) {
            var avail = 8 - (p & 7);
            var take = n < avail ? n : avail;
            v = (v << take) | ((_bits[p >> 3] >> (avail - take)) & ((1 << take) - 1));
            p += take;
            n -= take;
        }
        _bp = p;
        return v;
    }

    // next bit
    function bit() as Number {
        var p = _bp;
        _bp = p + 1;
        return (_bits[p >> 3] >> (7 - (p & 7))) & 1;
    }

    // Elias gamma code: z zeros, then z + 1 bits (the first is 1)
    function gamma() as Number {
        var z = 0;
        while (z < 8 && bit() == 0) { z++; }
        return z == 0 ? 1 : (1 << z) | getBits(z);
    }

    // bits per symbol of a muni layer with n palette entries: (2 * n + 1).bit_length()
    function symBits(n as Number) as Number {
        var v = 2 * n + 1;
        var b = 0;
        while (v > 0) { b++; v = v >> 1; }
        return b;
    }

    // Opens group g (rows 10g .. 10g + 9) of the muni layer in characters [a0, a1) of the tile string m:
    // loads its bits into _bits and returns the head of the layer (n, palette, 8 group starts).
    function openGroup(m as String, a0 as Number, a1 as Number, g as Number) as ByteArray {
        _gCode = -1;                                      // the cached rows no longer match _bits
        var n = slice(m, a0, a1, 0, 1)[0];
        var hl = 1 + 2 * n + 16;
        var hd = slice(m, a0, a1, 0, hl);
        var gs = u16(hd, 1 + 2 * n + 2 * g);
        var ge = (a1 - a0) / 4 * 3 - hl;                  // end of the data (padding included)
        for (var k = 0; k < 8; k++) {
            var o = u16(hd, 1 + 2 * n + 2 * k);
            if (o > gs && o < ge) { ge = o; }
        }
        _bits = slice(m, a0, a1, hl + gs, ge - gs);
        _bp = 0;
        return hd;
    }

    // Decodes the next row of the open group into a (80 symbols, the row below on entry):
    // 1 = same row; else commands 0 COPY L, 10 LEFT L, 110 NEXT L, 111 NEW sym L (sb = bits per symbol)
    function nextRow(a as Array<Number>, sb as Number) as Void {
        if (bit() == 1) { return; }
        var c = 0;
        while (c < 80) {
            if (bit() == 0) {
                c += gamma();
                continue;
            }
            var s;
            if (bit() == 0) {
                s = a[c - 1];
            } else if (bit() == 0) {
                var j = c + 1;
                while (j < 80 && a[j] == a[c]) { j++; }
                s = j < 80 ? a[j] : 0;
            } else {
                s = getBits(sb);
            }
            var e = c + gamma();
            if (e > 80) { e = 80; }
            for (var i = c; i < e; i++) { a[i] = s; }
            c = e;
        }
    }

    // -> [municipality index or -1, near a boundary (Boolean)]
    function muniAt(lat as Double, lon as Double) as Array {
        var code = tileCode(lat, lon);
        if (code != _muniCode) {
            _muni = loadTile(code);
            _muniCode = code;
        }
        var m = _muni;
        if (m == null) { return [-1, false]; }
        var rg = partRange(m, 0);
        var a0 = rg[0];
        var a1 = rg[1];
        if (a1 <= a0) { return [-1, false]; }
        var p = code / 100;
        var u = code % 100;
        var row = Math.floor(lat * 120.0d).toNumber() - p * 80;
        var col = Math.floor((lon - 100.0d) * 80.0d).toNumber() - u * 80;
        var g = row / 10;
        var r = row % 10;
        if (code != _gCode || g != _gGroup || r < _gRow || _gSyms == null || _gHead == null) {
            _gHead = openGroup(m, a0, a1, g);
            var z = new Array<Number>[80];
            for (var i = 0; i < 80; i++) { z[i] = 0; }
            _gSyms = z;
            _gRow = -1;
            _gGroup = g;
            _gCode = code;
        }
        var hd = _gHead as ByteArray;
        var a = _gSyms as Array<Number>;
        if (_gRow < r) {                                  // go on from the last decoded row of the group
            var sb = symBits(hd[0]);
            while (_gRow < r) {
                nextRow(a, sb);
                _gRow++;
            }
        }
        var sym = a[col];
        if (sym < 2) { return [-1, false]; }
        return [u16(hd, 1 + 2 * (sym / 2 - 1)), (sym & 1) != 0];
    }

    // municipality text "C100107|Chiyoda" split -> [code text "JCC 100107", name]
    function muniText(index as Number) as Array<String> {
        var chunk = index / Tiles.MUNI_CHUNK;
        if (chunk != _textChunk) {
            var id = Tiles.muniChunk(chunk);
            _text = id == null ? null : WatchUi.loadResource(id) as String;
            _textChunk = chunk;
        }
        var s = _text;
        if (s == null) { return ["", ""]; }
        for (var i = index % Tiles.MUNI_CHUNK; i > 0; i--) {
            var nl = s.find("\n");
            if (nl == null) { return ["", ""]; }
            s = s.substring(nl + 1, s.length()) as String;
        }
        var end = s.find("\n");
        if (end != null) { s = s.substring(0, end) as String; }
        var bar = s.find("|");
        if (bar == null) { return [s, ""]; }
        var head = s.substring(0, bar) as String;
        var name = s.substring(bar + 1, s.length()) as String;
        var kind = head.substring(0, 1) as String;
        var num = head.substring(1, head.length()) as String;
        var label = kind.equals("C") ? "JCC " + num : kind.equals("G") ? "JCG " + num : "--";
        return [label, name];
    }

    function points(code as Number, kind as Number) as ByteArray? {
        for (var i = 0; i < _points.size(); i++) {
            if (_points[i][0] == code) { return _points[i][kind] as ByteArray?; }
        }
        var t = loadTile(code);
        var e = [code, null, null];
        if (t != null) {
            var r1 = partRange(t, 1);
            var r2 = partRange(t, 2);
            e = [code, bytes(t.substring(r1[0], r1[1]) as String), bytes(t.substring(r2[0], r2[1]) as String)];
        }
        _points.add(e);
        if (_points.size() > POINT_CACHE) { _points = _points.slice(1, null); }
        return e[kind] as ByteArray?;
    }

    // distance (m) from (lat, lon) to the nearest point of tile (p, u), flat approximation
    function tileBound(lat as Double, lon as Double, kx as Double, p as Number, u as Number) as Double {
        var s = p / 1.5d;
        var n = (p + 1) / 1.5d;
        var w = 100.0d + u;
        var e = w + 1.0d;
        var dy = lat < s ? s - lat : lat > n ? lat - n : 0.0d;
        var dx = lon < w ? w - lon : lon > e ? lon - e : 0.0d;
        return Math.sqrt(dy * dy + dx * dx * kx * kx) * M_PER_DEG;
    }

    // -> [label, distance m, bearing deg, extra] or null when nothing within MAX_RING tiles
    function nearest(kind as Number, lat as Double, lon as Double) as Array? {
        var code = tileCode(lat, lon);
        if (code < 0) { return null; }
        var p0 = code / 100;
        var u0 = code % 100;
        var kx = Math.cos(Math.toRadians(lat)).toDouble();
        var best = -1.0d;
        var bestTile = -1;
        var bestOff = -1;
        var size = kind == KIND_SOTA ? 8 : 6;
        for (var r = 0; r <= MAX_RING; r++) {
            var any = false;
            for (var dp = -r; dp <= r; dp++) {
                for (var du = -r; du <= r; du++) {
                    if (dp.abs() != r && du.abs() != r) { continue; }
                    var p = p0 + dp;
                    var u = u0 + du;
                    if (p < 0 || p > 99 || u < 0 || u > 99) { continue; }
                    var bound = tileBound(lat, lon, kx, p, u);
                    if (best >= 0.0d && bound >= best) { continue; }
                    any = true;
                    var b = points(p * 100 + u, kind);
                    if (b == null) { continue; }
                    for (var o = 0; o + size <= b.size(); o += size) {
                        var plat = (p + (u16(b, o) + 0.5d) / 65536.0d) / 1.5d;
                        var plon = 100.0d + u + (u16(b, o + 2) + 0.5d) / 65536.0d;
                        var dy = plat - lat;
                        var dx = (plon - lon) * kx;
                        var d = Math.sqrt(dy * dy + dx * dx) * M_PER_DEG;
                        if (best < 0.0d || d < best) {
                            best = d;
                            bestTile = p * 100 + u;
                            bestOff = o;
                        }
                    }
                }
            }
            if (!any && best >= 0.0d) { break; }
        }
        if (bestTile < 0) { return null; }
        var b = points(bestTile, kind) as ByteArray;
        var p = bestTile / 100;
        var u = bestTile % 100;
        var plat = (p + (u16(b, bestOff) + 0.5d) / 65536.0d) / 1.5d;
        var plon = 100.0d + u + (u16(b, bestOff + 2) + 0.5d) / 65536.0d;
        var label;
        var extra = "";
        var summitAlt = null;
        if (kind == KIND_SOTA) {
            var w2 = u16(b, bestOff + 4);
            var w3 = u16(b, bestOff + 6);
            label = region(w3 >> 10) + "-" + (w3 & 0x3FF).format("%03d");
            summitAlt = w2 & 0xFFF;
            extra = summitAlt + "m " + (w2 >> 12) + "pt";
        } else {
            label = "JP-" + u16(b, bestOff + 4).format("%04d");
        }
        // [ref, distance m, bearing deg, extra text, tile code, record index, summit altitude m (SOTA) or null]
        return [label, distance(lat, lon, plat, plon), bearing(lat, lon, plat, plon), extra,
                bestTile, bestOff / size, summitAlt];
    }

    (:detail)
    // English name of record `index` of `kind` in tile `code` (loaded only when asked)
    function pointName(kind as Number, code as Number, index as Number) as String {
        // names of a 2 x 2 block of tiles: per tile "\nPPUU|" + sota names ^-joined + "|" + pota names
        // ^-joined (build_watch.py)
        var id = Names.block(code);
        if (id == null) { return ""; }
        // make room by dropping the lookup caches first
        // (they are rebuilt on the next position change; the caller keeps the name)
        releaseMuni();
        _points = [];
        var s = WatchUi.loadResource(id) as String;
        var k = s.find("\n" + code.toString() + "|");
        if (k == null) { return ""; }
        s = s.substring(k + 1, s.length()) as String;
        var end = s.find("\n");
        if (end != null) { s = s.substring(0, end) as String; }
        return expandName(splitField(splitField(s, "|", kind), "^", index));
    }

    (:detail)
    // common pieces of text are stored as one character each (U+0100 + i = piece i of nameTokens)
    function expandName(s as String) as String {
        var cs = s.toCharArray();
        var packed = false;
        for (var i = 0; i < cs.size(); i++) {
            if (cs[i].toNumber() >= Names.TOKEN0) { packed = true; break; }
        }
        if (!packed) { return s; }
        var tokens = WatchUi.loadResource(Rez.JsonData.nameTokens) as String;
        var out = "";
        for (var i = 0; i < cs.size(); i++) {
            var n = cs[i].toNumber();
            out += n >= Names.TOKEN0 ? splitField(tokens, "|", n - Names.TOKEN0) : cs[i].toString();
        }
        return out;
    }

    function region(i as Number) as String {
        if (_regions == null) {
            var s = WatchUi.loadResource(Rez.JsonData.sotaRegions) as String;
            var list = [] as Array<String>;
            var bar = s.find("|");
            while (bar != null) {
                list.add(s.substring(0, bar) as String);
                s = s.substring(bar + 1, s.length()) as String;
                bar = s.find("|");
            }
            list.add(s);
            _regions = list;
        }
        var r = _regions as Array<String>;
        return i < r.size() ? r[i] : "?";
    }

    function distance(lat1 as Double, lon1 as Double, lat2 as Double, lon2 as Double) as Double {
        var f1 = Math.toRadians(lat1);
        var f2 = Math.toRadians(lat2);
        var df = f2 - f1;
        var dl = Math.toRadians(lon2 - lon1);
        var a = Math.sin(df / 2) * Math.sin(df / 2) + Math.cos(f1) * Math.cos(f2) * Math.sin(dl / 2) * Math.sin(dl / 2);
        if (a > 1.0d) { a = 1.0d; }
        if (a < 0.0d) { a = 0.0d; }
        return (2 * 6371008.8d * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a))).toDouble();
    }

    function bearing(lat1 as Double, lon1 as Double, lat2 as Double, lon2 as Double) as Double {
        var f1 = Math.toRadians(lat1);
        var f2 = Math.toRadians(lat2);
        var dl = Math.toRadians(lon2 - lon1);
        var y = Math.sin(dl) * Math.cos(f2);
        var x = Math.cos(f1) * Math.sin(f2) - Math.sin(f1) * Math.cos(f2) * Math.cos(dl);
        var b = Math.toDegrees(Math.atan2(y, x)).toDouble();
        return b < 0 ? b + 360.0d : b;
    }

    function distText(m as Double) as String {
        return m < 1000.0d ? m.format("%d") + "m" : (m / 1000.0d).format(m < 10000.0d ? "%.2f" : "%.1f") + "km";
    }

    function compass(deg as Double) as String {
        var names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"];
        return names[((deg + 22.5d) / 45.0d).toNumber() % 8];
    }
}
