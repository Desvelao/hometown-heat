import math

import pytest

from citygen.geo import LocalProjection, haversine


def test_round_trip():
    p = LocalProjection(41.4, 2.15)
    x, z = p.to_xz(41.405, 2.16)
    lat, lon = p.to_latlon(x, z)
    assert lat == pytest.approx(41.405, abs=1e-9) and lon == pytest.approx(2.16, abs=1e-9)


def test_axes_and_distances():
    p = LocalProjection(41.4, 2.15)
    x, z = p.to_xz(41.405, 2.16)
    assert x > 0 and z < 0, "east is +x, north is -z"
    assert math.hypot(x, z) == pytest.approx(haversine(41.4, 2.15, 41.405, 2.16), rel=1e-3)


def test_bounds_from_bbox():
    p = LocalProjection.for_bbox((41.399, 2.15, 41.401, 2.153))
    b = p.bounds((41.399, 2.15, 41.401, 2.153))
    assert b["min"][0] < 0 < b["max"][0] and b["min"][1] < 0 < b["max"][1]
    assert b["max"][1] - b["min"][1] == pytest.approx(222.4, abs=0.5)
