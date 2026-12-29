"""Stage 2: OSM data for the area. Cached in <out>/source/osm.json; --osm-file reads a file instead; a blank city has none."""
import json

from citygen import osm


def run(ctx: dict) -> None:
    if ctx.get("blank"):  # nothing to download: an empty city to design by hand
        ctx["osm"] = {"elements": []}
        return
    cache = ctx["out"] / "source" / "osm.json"
    if ctx.get("geofabrik"):
        ctx["osm_file"] = osm.download_geofabrik(ctx["geofabrik"], ctx["out"].parent / "_downloads")
    if ctx.get("osm_file"):
        ctx["osm"] = osm.load_file(ctx["osm_file"], ctx.get("bbox"))
        _keep(cache, ctx["osm"])  # as a download would: `citygen import` rebuilds from it
        return
    if cache.exists() and not ctx.get("refresh"):
        ctx["osm"] = osm.load_file(cache)
        ctx.setdefault("log", []).append(f"using cached {cache} (--refresh downloads again)")
        return
    data = osm.download(ctx["bbox"])
    _keep(cache, data)
    ctx["osm"] = data


def _keep(cache, data: dict) -> None:
    cache.parent.mkdir(parents=True, exist_ok=True)
    (cache.parent / ".gdignore").write_text("", encoding="utf-8")
    cache.write_text(json.dumps(data), encoding="utf-8")
