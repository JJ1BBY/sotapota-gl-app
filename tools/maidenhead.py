"""Reference Maidenhead locator (Python), used to make test vectors for the Monkey C code."""
from __future__ import annotations


def locator(lat: float, lon: float, pairs: int = 4) -> str:
    x = min(max(lon + 180.0, 0.0), 360.0 - 1e-9)
    y = min(max(lat + 90.0, 0.0), 180.0 - 1e-9)
    a, b = int(x // 20), int(y // 10)
    s = chr(65 + a) + chr(65 + b)
    x -= a * 20; y -= b * 10
    if pairs >= 2:
        a, b = int(x // 2), int(y // 1)
        s += f"{a}{b}"; x -= a * 2; y -= b
    if pairs >= 3:
        a, b = int(x * 12), int(y * 24)
        s += chr(97 + a) + chr(97 + b); x -= a / 12; y -= b / 24
    if pairs >= 4:
        a, b = int(x * 120), int(y * 240)
        s += f"{a}{b}"
    return s


# (name, lat, lon); points chosen away from cell edges so float rounding cannot flip a character
VECTORS = [
    ("Tokyo Station", 35.681236, 139.767125),
    ("Mt Fuji summit", 35.360556, 138.727778),
    ("Sapporo", 43.068661, 141.350755),
    ("Naha", 26.212401, 127.680932),
    ("Greenwich", 51.477500, -0.001400),
    ("Sydney", -33.856784, 151.215297),
    ("Lima", -12.046374, -77.042793),
    ("Null Island+", 0.010000, 0.010000),
    ("Far NW", 89.990000, -179.990000),
    ("Far SE", -89.990000, 179.990000),
]

if __name__ == "__main__":
    for name, lat, lon in VECTORS:
        print(f'{name:16s} {lat:11.6f} {lon:12.6f} {locator(lat, lon)}')
