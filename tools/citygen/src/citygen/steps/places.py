"""Stage 2b (opt-in): shops and places from Overture Maps, cached in <out>/source/places.json by
`citygen import <id> places`. Each one becomes a node tagged like OpenStreetMap's, so the gameplay and props stages
treat it like any other (except that they add no respray garages). Business names are never downloaded into the cache: the game shows category words only.
Without the file, nothing happens."""
from __future__ import annotations

import json
from pathlib import Path

from citygen.geo import haversine
from citygen.steps.gameplay import _position, anchor_type
from citygen.steps.props import label

CREDIT = "Overture Maps Foundation"
MIN_CONFIDENCE = 0.5
SAME_PLACE = 25.0          # metres: two places of one type this close are one

# No police or hospitals: you respawn at those, and Overture files surgeries and offices as hospitals.
# Overture taxonomy.primary (or basic_category) -> the OpenStreetMap tag meaning the same
_TAGS = {
    "amenity": {
        "fuel": ["gas_station"], "marketplace": ["public_market", "farmers_market"],
        "cafe": ["cafe", "coffee_shop"], "bar": ["bar", "cocktail_bar", "tapas_bar"], "pub": ["pub"],
        "fast_food": ["fast_food_restaurant", "burger_restaurant", "doner_kebab_restaurant"],
        "ice_cream": ["ice_cream_shop"],
    },
    "shop": {
        "car_repair": ["automotive_repair", "auto_body_shop", "tire_shop", "tire_dealer_and_repair"],
        "bakery": ["bakery"], "butcher": ["butcher_shop"], "greengrocer": ["produce_store"],
        "supermarket": ["grocery_store", "supermarket"], "convenience": ["convenience_store"],
        "clothes": ["clothing_store", "childrens_clothing_store", "womens_clothing_store", "mens_clothing_store"],
        "shoes": ["shoe_store", "orthopedic_shoe_store"], "hairdresser": ["hair_salon", "barber"],
        "beauty": ["beauty_salon", "nail_salon", "beauty_supply_store"], "florist": ["florist", "flowers_and_gifts_store"],
        "books": ["bookstore"], "optician": ["eyewear_store", "optometry"], "pharmacy": ["pharmacy"],
        "jewelry": ["jewelry_store", "watch_store"], "electronics": ["electronics_store", "computer_store"],
        "mobile_phone": ["mobile_phone_store"], "hardware": ["hardware_store"], "bicycle": ["bike_store"],
        "pet": ["pet_store"], "toys": ["toy_store"], "furniture": ["furniture_store"],
        "laundry": ["laundromat", "dry_cleaning"],
    },
}
CATEGORY = {name: (key, value) for key, values in _TAGS.items() for value, names in values.items() for name in names}


def cache_path(out: Path) -> Path:
    return Path(out) / "source" / "places.json"


def tags(place: dict) -> dict | None:
    """OSM-like tags for a cached place, or None when the game has no use for it."""
    names = [place.get("category"), place.get("basic_category")]
    for name in names:
        if name in CATEGORY:
            key, value = CATEGORY[name]
            return {key: value}
    if any(n and n.endswith("_restaurant") for n in names) or "restaurant" in names:
        return {"amenity": "restaurant"}
    if place.get("group") == "shopping":
        return {"shop": "yes"}
    return None


def reduce(row: dict) -> dict:
    """What is kept of an Overture place record: no names, phones or addresses."""
    taxonomy = row.get("taxonomy") or {}
    lat, lon = row["position"]
    return {"id": row["id"], "lat": round(lat, 7), "lon": round(lon, 7),
            "confidence": round(row.get("confidence") or 0.0, 3), "status": row.get("operating_status"),
            "category": taxonomy.get("primary"), "basic_category": row.get("basic_category"),
            "group": (taxonomy.get("hierarchy") or [None])[0],
            "licenses": sorted({s["license"] for s in row.get("sources") or [] if s.get("license")})}


def download(out: Path, bbox: tuple[float, float, float, float]) -> list[dict]:
    from overturemaps import core  # heavy (pyarrow): only the import command needs it
    from shapely import from_wkb

    s, w, n, e = bbox
    reader = core.record_batch_reader("place", (w, s, e, n))
    if reader is None:
        raise OSError("Overture Maps returned nothing")
    places = []
    for row in reader.read_all().to_pylist():
        point = from_wkb(row["geometry"])
        places.append(reduce({**row, "position": (point.y, point.x)}))
    path = cache_path(out)
    path.parent.mkdir(parents=True, exist_ok=True)
    (path.parent / ".gdignore").write_text("", encoding="utf-8")
    path.write_text(json.dumps(places), encoding="utf-8")
    return places


def _type(t: dict) -> str:
    """What makes two places the same kind: the anchor type, or for plain shops and bars the sign."""
    anchor = anchor_type(t)
    return anchor if anchor not in (None, "shop") else label(t)


def nodes(places: list[dict], existing: list[dict]) -> list[dict]:
    """Synthetic OSM nodes for the usable places that `existing` elements do not have already."""
    taken: dict[str, list] = {}
    for el in existing:
        kind = _type(el.get("tags", {}))
        position = _position(el) if kind else None
        if position:
            taken.setdefault(kind, []).append(position)
    out = []
    for p in sorted(places, key=lambda p: (-p["confidence"], p["id"])):
        t = tags(p)
        if t is None or p.get("status") == "permanently_closed":
            continue
        if p["confidence"] < MIN_CONFIDENCE:
            continue
        kind = _type(t)
        if any(haversine(p["lat"], p["lon"], *q) < SAME_PLACE for q in taken.get(kind, [])):
            continue
        taken.setdefault(kind, []).append((p["lat"], p["lon"]))
        out.append({"type": "node", "id": "ov" + p["id"].replace("-", ""), "lat": p["lat"], "lon": p["lon"], "tags": t})
    return out


def run(ctx: dict) -> None:
    path = cache_path(ctx["out"])
    if not path.exists():
        return
    s, w, n, e = ctx["bbox"]
    places = [p for p in json.loads(path.read_text(encoding="utf-8")) if s <= p["lat"] <= n and w <= p["lon"] <= e]
    elements = ctx["osm"]["elements"]
    added = nodes(places, elements)
    ctx["osm"] = {**ctx["osm"], "elements": elements + added}
    ctx.setdefault("credits", []).append(CREDIT)
    ctx.setdefault("log", []).append(f"Overture: {len(added)} places added to OpenStreetMap's")
