"""Local metric projection: degrees <-> metres around an origin.

An equirectangular projection centred on the area is accurate to well under 0.1 % over a few kilometres,
which is all a city package needs, and it keeps citygen free of a projection library.
Axes follow the package format: x east, z south (Godot's -z is north).
"""
from __future__ import annotations

import math

EARTH_RADIUS = 6371008.8  # mean radius, metres


class LocalProjection:
    def __init__(self, lat0: float, lon0: float):
        self.lat0 = lat0
        self.lon0 = lon0
        self._kx = EARTH_RADIUS * math.cos(math.radians(lat0)) * math.pi / 180.0
        self._kz = EARTH_RADIUS * math.pi / 180.0

    @classmethod
    def for_bbox(cls, bbox: tuple[float, float, float, float]) -> "LocalProjection":
        s, w, n, e = bbox
        return cls((s + n) / 2.0, (w + e) / 2.0)

    def to_xz(self, lat: float, lon: float) -> tuple[float, float]:
        return (lon - self.lon0) * self._kx, -(lat - self.lat0) * self._kz

    def to_latlon(self, x: float, z: float) -> tuple[float, float]:
        return self.lat0 - z / self._kz, self.lon0 + x / self._kx

    def bounds(self, bbox: tuple[float, float, float, float]) -> dict:
        """The bbox as package bounds: min = north-west corner, max = south-east corner."""
        s, w, n, e = bbox
        x0, z0 = self.to_xz(n, w)
        x1, z1 = self.to_xz(s, e)
        return {"min": [round(x0, 2), round(z0, 2)], "max": [round(x1, 2), round(z1, 2)]}


def haversine(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    """Great-circle distance in metres (tests use it to check the projection)."""
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp, dl = p2 - p1, math.radians(lon2 - lon1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * EARTH_RADIUS * math.asin(math.sqrt(a))
