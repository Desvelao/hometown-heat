"""Where the game puts things for a point: `core/missions/places.gd` `snap` and `roadside`, over the drivable
roads (the ones the traffic graph is built from). Change both together. Positions are metres [x, z]."""
from __future__ import annotations

from shapely.geometry import LineString, Point
from shapely.strtree import STRtree

from citygen.graph import DRIVABLE

SIDEWALK = 1.6  # metres beyond the kerb
ON_LINE = 0.1


class Roads:
    def __init__(self, roads: list[dict]):
        self.segments, self.widths = [], []
        for r in roads:
            if r.get("kind") not in DRIVABLE:
                continue
            for a, b in zip(r["points"], r["points"][1:]):
                if a != b:
                    self.segments.append(LineString([a, b]))
                    self.widths.append(r["width"])
        self.tree = STRtree(self.segments) if self.segments else None

    def _nearest(self, p) -> tuple[list[float], int]:
        i = int(self.tree.nearest(Point(p)))
        seg = self.segments[i]
        q = seg.interpolate(seg.project(Point(p)))
        return [round(q.x, 2), round(q.y, 2)], i

    def snap(self, p) -> list[float]:
        """The nearest point on any road centre line, or `p` itself in a city without roads."""
        return list(p) if self.tree is None else self._nearest(p)[0]

    def roadside(self, p) -> list[float]:
        """Beside the road, on the side `p` is on (across that stretch for a spot on the centre line)."""
        if self.tree is None:
            return list(p)
        on, i = self._nearest(p)
        dx, dz = p[0] - on[0], p[1] - on[1]
        if (dx * dx + dz * dz) ** 0.5 < ON_LINE:
            (x0, z0), (x1, z1) = self.segments[i].coords
            dx, dz = z1 - z0, -(x1 - x0)  # Godot's Vector2.orthogonal()
        n = (dx * dx + dz * dz) ** 0.5
        reach = self.widths[i] / 2.0 + SIDEWALK
        return [round(on[0] + dx / n * reach, 2), round(on[1] + dz / n * reach, 2)]
