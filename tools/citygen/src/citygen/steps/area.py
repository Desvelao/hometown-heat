"""Stage 1: the area to generate, from --bbox or a place name (--city, looked up on Nominatim)."""
from citygen import osm

MAX_SPAN_DEG = 0.2  # about 22 km north-south


def check_bbox(bbox) -> str | None:
    """Why `bbox` (south, west, north, east) cannot be generated, or None. Shared by the build and the editor's picker."""
    try:
        s, w, n, e = (float(v) for v in bbox)
    except (TypeError, ValueError):
        return "an area is south, west, north, east in degrees"
    if not (-90 <= s < n <= 90 and -180 <= w < e <= 180):
        return f"bad bbox {list(bbox)}"
    if (n - s) > MAX_SPAN_DEG + 1e-9 or (e - w) > MAX_SPAN_DEG + 1e-9:  # a box of exactly 0.2 is fine, floats or not
        return "area too large (over ~20 km): pick a neighbourhood or a smaller bbox"
    return None


def run(ctx: dict) -> None:
    if ctx.get("bbox") is None:
        if not ctx.get("city_name"):
            raise ValueError("give a bbox or a city name")
        ctx["bbox"] = osm.geocode(ctx["city_name"])
    error = check_bbox(ctx["bbox"])
    if error:
        raise ValueError(error)
