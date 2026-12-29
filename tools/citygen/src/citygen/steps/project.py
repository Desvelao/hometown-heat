"""Stage 3: the local metric projection and the playable bounds in metres."""
from shapely.geometry import box

from citygen.geo import LocalProjection


def run(ctx: dict) -> None:
    proj = LocalProjection.for_bbox(ctx["bbox"])
    ctx["proj"] = proj
    ctx["bounds"] = proj.bounds(ctx["bbox"])
    (x0, z0), (x1, z1) = ctx["bounds"]["min"], ctx["bounds"]["max"]
    ctx["bounds_box"] = box(x0, z0, x1, z1)
    ctx.setdefault("base", {})


def to_xz(ctx: dict, coords) -> list[tuple[float, float]]:
    proj = ctx["proj"]
    return [proj.to_xz(lat, lon) for lat, lon in coords]
