import sys, pathlib
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "tools"))
from maidenhead import locator


def test_known():
    # published examples: W1AW (Newington CT) is FN31pr, Munich JN58td
    assert locator(41.714775, -72.727260, 3) == "FN31pr"
    assert locator(48.146, 11.608, 3) == "JN58td"


def test_lengths():
    assert len(locator(35.0, 139.0, 1)) == 2
    assert len(locator(35.0, 139.0, 4)) == 8


def test_edges_clamped():
    assert locator(90.0, 180.0, 2) == "RR99"
    assert locator(-90.0, -180.0, 2) == "AA00"
