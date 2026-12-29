"""OpenStreetMap access: Overpass downloads, Nominatim place lookup, and reading Overpass JSON files.

Every city starts from OpenStreetMap; `citygen import` can add other open data (steps/catastro.py, steps/places.py),
each credited in the city's attribution. Google Maps data is never used (its terms forbid it).
Requests carry a generic User-Agent naming the tool, and nothing about the user.
"""
from __future__ import annotations

import json
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

from citygen import __version__

# Public Overpass instances, tried in order: the main one is often busy (HTTP 429/502/504).
OVERPASS_URLS = [
    "https://overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
    "https://overpass.private.coffee/api/interpreter",
]
NOMINATIM_URL = "https://nominatim.openstreetmap.org/search"
USER_AGENT = f"citygen/{__version__} (offline game city generator)"
ATTRIBUTION = "© OpenStreetMap contributors"


def overpass_query(bbox: tuple[float, float, float, float]) -> str:
    s, w, n, e = bbox
    b = f"({s},{w},{n},{e})"
    return f"""[out:json][timeout:120];
(
  way["highway"]{b};
  way["building"]{b};
  relation["building"]["type"="multipolygon"]{b};
  way["leisure"~"^(park|garden|playground|pitch|marina)$"]{b};
  relation["leisure"~"^(park|garden)$"]{b};
  way["landuse"~"^(grass|recreation_ground|village_green|meadow|reservoir|basin|port)$"]{b};
  way["natural"="water"]{b};
  relation["natural"="water"]{b};
  way["waterway"="riverbank"]{b};
  way["place"="square"]{b};
  way["man_made"="pier"]{b};
  nwr["amenity"~"^(police|hospital|clinic|fuel|marketplace|telephone)$"]{b};
  nwr["harbour"]{b};
  node["shop"]{b};
  node["amenity"~"^(cafe|bar|pub|restaurant|fast_food|ice_cream)$"]{b};
  node["natural"="tree"]{b};
  node["highway"~"^(traffic_signals|crossing)$"]{b};
  way["railway"~"^(rail|tram|light_rail|narrow_gauge)$"]{b};
);
out geom;"""


def _get(url: str, data: bytes | None = None, timeout: float = 180.0) -> bytes:
    req = urllib.request.Request(url, data=data, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read()


def download(bbox: tuple[float, float, float, float], rounds: int = 2) -> dict:
    body = urllib.parse.urlencode({"data": overpass_query(bbox)}).encode()
    errors = []
    for attempt in range(rounds):
        for url in OVERPASS_URLS:
            try:
                print(f"downloading from {url} ...", file=sys.stderr, flush=True)
                return json.loads(_get(url, data=body))
            except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as e:
                errors.append(f"{url}: {e}")
        if attempt + 1 < rounds:
            time.sleep(10)
    raise OSError("every Overpass server failed:\n  " + "\n  ".join(errors))


def geocode(name: str) -> tuple[float, float, float, float]:
    """Bounding box (south, west, north, east) of a place name, from Nominatim."""
    query = urllib.parse.urlencode({"q": name, "format": "jsonv2", "limit": 1})
    results = json.loads(_get(f"{NOMINATIM_URL}?{query}", timeout=30.0))
    if not results:
        raise LookupError(f"no place found for {name!r}")
    s, n, w, e = (float(v) for v in results[0]["boundingbox"])
    return s, w, n, e


def search(name: str, limit: int = 5) -> list[dict]:
    """Places matching `name` from Nominatim, for the editor's area picker: [{name, bbox: [s, w, n, e]}]."""
    query = urllib.parse.urlencode({"q": name, "format": "jsonv2", "limit": limit})
    out = []
    for r in json.loads(_get(f"{NOMINATIM_URL}?{query}", timeout=30.0)):
        s, n, w, e = (float(v) for v in r["boundingbox"])
        out.append({"name": r.get("display_name", name), "bbox": [s, w, n, e]})
    return out


GEOFABRIK_URL = "https://download.geofabrik.de/{region}-latest.osm.pbf"


def download_geofabrik(region: str, cache_dir: Path) -> Path:
    """The Geofabrik extract of `region` (e.g. "europe/spain/cataluna"), downloaded once into `cache_dir`."""
    cache_dir.mkdir(parents=True, exist_ok=True)
    (cache_dir / ".gdignore").write_text("", encoding="utf-8")  # Godot must not import extracts
    path = cache_dir / (region.replace("/", "_") + ".osm.pbf")
    if not path.exists():
        print(f"downloading {GEOFABRIK_URL.format(region=region)} (large: this takes a while) ...", file=sys.stderr, flush=True)
        req = urllib.request.Request(GEOFABRIK_URL.format(region=region), headers={"User-Agent": USER_AGENT})
        tmp = path.with_suffix(".part")
        with urllib.request.urlopen(req, timeout=600) as resp, open(tmp, "wb") as f:
            while chunk := resp.read(1 << 20):
                f.write(chunk)
        tmp.rename(path)
    return path


def load_file(path: Path, bbox: tuple[float, float, float, float] | None = None) -> dict:
    """Overpass JSON, or an OSM extract (.osm.pbf / .osm / .osm.bz2, cut to `bbox`)."""
    name = Path(path).name
    if name.endswith((".pbf", ".osm", ".osm.bz2", ".osm.gz")):
        if bbox is None:
            raise ValueError("an OSM extract needs a bbox (or --city) to cut out the area")
        from citygen import osm_file
        return osm_file.load(Path(path), bbox)
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    if not isinstance(data, dict) or not isinstance(data.get("elements"), list):
        raise ValueError(f"{path} is not Overpass JSON (no 'elements' list)")
    return data


def way_coords(el: dict) -> list[tuple[float, float]]:
    """[(lat, lon), ...] of a way returned with `out geom`."""
    return [(p["lat"], p["lon"]) for p in el.get("geometry", []) if p]


def assemble_rings(members: list[dict], role: str = "outer") -> list[list[tuple[float, float]]]:
    """Joins the member ways of a multipolygon with the given role into closed rings."""
    pieces = [way_coords(m) for m in members if m.get("type") == "way" and m.get("role", "outer") == role]
    pieces = [p for p in pieces if len(p) >= 2]
    rings = []
    while pieces:
        ring = list(pieces.pop(0))
        changed = True
        while ring[0] != ring[-1] and changed:
            changed = False
            for i, p in enumerate(pieces):
                if p[0] == ring[-1]:
                    ring += p[1:]
                elif p[-1] == ring[-1]:
                    ring += list(reversed(p))[1:]
                elif p[-1] == ring[0]:
                    ring = p[:-1] + ring
                elif p[0] == ring[0]:
                    ring = list(reversed(p))[:-1] + ring
                else:
                    continue
                pieces.pop(i)
                changed = True
                break
        if ring[0] == ring[-1] and len(ring) >= 4:
            rings.append(ring)
    return rings


def element_id(el: dict) -> str:
    return f"{el['type'][0]}{el['id']}"
