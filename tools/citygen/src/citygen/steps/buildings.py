"""Stage 5: buildings. Height from `height`, else `building:levels`, else a default per kind; the kind
(residential, commercial, office, industrial, civic) from the building type and its amenity/shop tags."""
from __future__ import annotations

from shapely.geometry import Polygon

from citygen import osm
from citygen.steps.project import to_xz
from citygen.steps.roads import _number

LEVEL_HEIGHT = 3.2
DEFAULT_HEIGHT = {"residential": 12.0, "commercial": 7.0, "office": 20.0, "industrial": 8.0, "civic": 12.0}
MIN_AREA = 12.0  # m²: sheds and mapping fragments below this are dropped

BUILDING_KIND = {
    **dict.fromkeys(["residential", "apartments", "house", "detached", "terrace", "semidetached_house",
                     "dormitory", "bungalow", "hotel"], "residential"),
    **dict.fromkeys(["commercial", "retail", "supermarket", "kiosk", "shop"], "commercial"),
    **dict.fromkeys(["office"], "office"),
    **dict.fromkeys(["industrial", "warehouse", "factory", "garage", "garages", "hangar", "service",
                     "shed", "storage_tank", "parking"], "industrial"),
    **dict.fromkeys(["civic", "public", "government", "school", "university", "college", "kindergarten",
                     "hospital", "church", "cathedral", "chapel", "mosque", "synagogue", "temple",
                     "train_station", "transportation", "fire_station", "police", "sports_hall",
                     "stadium", "museum", "library", "townhall"], "civic"),
}
CIVIC_AMENITIES = {"school", "hospital", "police", "fire_station", "townhall", "library", "place_of_worship",
                   "university", "college", "community_centre", "theatre", "courthouse"}


def kind(tags: dict) -> str:
    k = BUILDING_KIND.get(tags.get("building", ""))
    if k:
        return k
    if tags.get("amenity") in CIVIC_AMENITIES:
        return "civic"
    if tags.get("office"):
        return "office"
    if tags.get("shop"):
        return "commercial"
    return "residential"


def height(k: str, tags: dict) -> float:
    h = _number(tags.get("height"))
    if h is None:
        levels = _number(tags.get("building:levels"))
        if levels is not None:
            h = levels * LEVEL_HEIGHT + 1.0
    if h is None or h <= 0:
        h = DEFAULT_HEIGHT[k]
    return round(min(max(h, 2.5), 400.0), 1)


def _footprints(el: dict) -> list[list[tuple[float, float]]]:
    if el["type"] == "way":
        return [osm.way_coords(el)]
    return osm.assemble_rings(el.get("members", []), "outer")


def run(ctx: dict) -> None:
    out = []
    for el in ctx["osm"]["elements"]:
        tags = el.get("tags", {})
        if "building" not in tags or el["type"] not in ("way", "relation") or tags.get("building") == "no":
            continue
        k = kind(tags)
        h = height(k, tags)
        for i, ring in enumerate(_footprints(el)):
            if len(ring) < 4:
                continue
            poly = Polygon(to_xz(ctx, ring))
            if not poly.is_valid:
                poly = poly.buffer(0)
            if poly.geom_type != "Polygon" or poly.area < MIN_AREA:
                continue
            if not ctx["bounds_box"].contains(poly.centroid):
                continue
            poly = poly.simplify(0.25)
            coords = list(poly.exterior.coords)[:-1]
            if len(coords) < 3:
                continue
            b = {"id": osm.element_id(el) + (f".{i}" if i else ""), "kind": k, "height": h,
                 "footprint": [[round(x, 2), round(z, 2)] for x, z in coords]}
            if tags.get("name"):
                b["name"] = tags["name"]
            out.append(b)
    ctx["base"]["buildings"] = out
