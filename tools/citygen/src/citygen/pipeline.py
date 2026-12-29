"""citygen's pipeline: nine stages over one shared context.

    build  = area -> download -> project -> roads -> buildings -> land -> gameplay   (writes source/base.json)
             then export
    export = overrides -> write                                                       (offline, seconds)

Edits never touch base.json: they live in overrides.json and are applied on every export.
"""
from __future__ import annotations

import json
from pathlib import Path

from citygen import osm
from citygen.steps import area, buildings, catastro, download, gameplay, land, overrides, places, project, props, rails, roads, write

# `places` and `catastro` are opt-in: they do nothing unless `citygen import` cached their data in <out>/source/.
BASE_STAGES = [
    ("area", area.run),            # 1. bbox or place name -> ctx["bbox"]
    ("download", download.run),    # 2. Overpass (cached) or --osm-file -> ctx["osm"]
    ("places", places.run),        # 2b. Overture places, if imported
    ("project", project.run),      # 3. local metric projection and bounds
    ("roads", roads.run),          # 4. roads with kinds and widths
    ("buildings", buildings.run),  # 5. extruded footprints with heights
    ("catastro", catastro.run),    # 5b. Spanish Catastro buildings, if imported
    ("land", land.run),            # 6. parks, water, plazas
    ("rails", rails.run),          # 6b. railways and tram lines
    ("props", props.run),          # 6c. trees, lamps, lanterns, awnings, crossings; traffic signal points
    ("gameplay", gameplay.run),    # 7. place anchors and spawn
]
EXPORT_STAGES = [
    ("overrides", overrides.run),  # 9. your edits (overrides.json)
    ("write", write.run),          # 8. chunks + city.json
]


BLANK_ATTRIBUTION = "Hand-made map"  # no OpenStreetMap data in a blank city, so no OSM credit


def base_path(out: Path) -> Path:
    return Path(out) / "source" / "base.json"


def build(out: Path, city_id: str, name: str | None = None, bbox=None, city_name: str | None = None,
          osm_file: Path | None = None, refresh: bool = False, geofabrik: str | None = None, progress=None, blank: bool = False,
          force: bool = False) -> dict:
    """`progress(stage)`, if given, is called with each stage's name just before it runs (the editor shows it).
    `blank`: no OpenStreetMap data at all, an empty city of the area to design by hand (bbox required).
    A city with edits (overrides.json) keeps its area unless `force`: the edits are metres from its centre."""
    ctx = {"out": Path(out), "bbox": bbox, "city_name": city_name, "osm_file": osm_file, "refresh": refresh,
           "geofabrik": geofabrik, "blank": blank}
    for stage_name, stage in BASE_STAGES:
        if progress:
            progress(stage_name)
        stage(ctx)
        if stage_name == "area" and _area_changed(Path(out), ctx["bbox"]):
            if (Path(out) / "overrides.json").exists() and not force:
                raise ValueError(f"{out} has edits (overrides.json) made for another area: they would all move. "
                                 "Build the same --bbox, use another --id, or give --force")
            ctx["refresh"] = True  # the cached download is of the old area
    proj = ctx["proj"]
    base = {
        "format": 1,
        "id": city_id,
        "name": name or city_name or city_id,
        "attribution": " · ".join([BLANK_ATTRIBUTION if blank else osm.ATTRIBUTION, *ctx.get("credits", [])]),
        "bounds": ctx["bounds"],
        "source": {"bbox": list(ctx["bbox"]), "origin": [proj.lat0, proj.lon0]},
        "ramps": [],
        **ctx["base"],
    }
    path = base_path(out)
    path.parent.mkdir(parents=True, exist_ok=True)
    # Godot must not import or export the cache (several MB of JSON the game never reads).
    (path.parent / ".gdignore").write_text("", encoding="utf-8")
    path.write_text(json.dumps(base, ensure_ascii=False), encoding="utf-8")
    if progress:
        progress("export")
    result = export(out)
    result["log"] = ctx.get("log", []) + result.get("log", [])
    return result


def _area_changed(out: Path, bbox) -> bool:
    """Whether a city built in `out` covers another area than `bbox`."""
    if not base_path(out).exists():
        return False
    old = load_base(out).get("source", {}).get("bbox")
    return old is not None and any(abs(float(a) - float(b)) > 1e-6 for a, b in zip(old, bbox))


def rebuild(out: Path) -> dict:
    """Builds a city again from its cached OpenStreetMap data, with the same area (so overrides.json still fits) and
    name. Offline; this is how imported data gets into a city."""
    base = load_base(out)
    if base.get("attribution", "").startswith(BLANK_ATTRIBUTION):
        raise ValueError("a blank, hand-made city takes no imported data")
    cache = Path(out) / "source" / "osm.json"
    if not cache.exists():
        raise FileNotFoundError(f"{cache} is missing: run `citygen build` again (--osm-file or --geofabrik); it keeps imports")
    return build(out, base["id"], name=base["name"], bbox=tuple(base["source"]["bbox"]))


def load_base(out: Path) -> dict:
    path = base_path(out)
    if not path.exists():
        raise FileNotFoundError(f"{path} is missing: run `citygen build` for this city first")
    return json.loads(path.read_text(encoding="utf-8"))


def export(out: Path) -> dict:
    ctx = {"out": Path(out), "base": load_base(out)}
    for _, stage in EXPORT_STAGES:
        stage(ctx)
    return {"counts": ctx["counts"], "written": ctx["written"], "log": ctx.get("log", [])}
