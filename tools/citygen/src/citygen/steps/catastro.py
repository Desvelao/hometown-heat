"""Stage 5b (opt-in): buildings from the Spanish Catastro (INSPIRE download, one zip per municipality), cached in
<out>/source/catastro/ by `citygen import <id> catastro`. Where the Catastro has buildings they replace the OSM
ones, which keep their name and civic kind; OSM buildings outside its coverage stay. Without a zip, nothing happens.

Each building part becomes a footprint of its own height (touching parts of one building with the same floors are
merged; parts with no floors above ground, such as patios and pools, are left out), cut back from drivable roads so
that narrow old-town streets stay passable."""
from __future__ import annotations

import io
import re
import urllib.parse
import xml.etree.ElementTree as ET
import zipfile
from collections import defaultdict
from pathlib import Path

from pyproj import Transformer
from shapely.geometry import LineString, Polygon
from shapely.ops import unary_union
from shapely.strtree import STRtree

from citygen import osm
from citygen.steps.buildings import MIN_AREA, height
from citygen.steps.props import DRIVABLE

FEED_URL = "https://www.catastro.hacienda.gob.es/INSPIRE/buildings/{province}/ES.SDGC.bu.atom_{province}.xml"
CREDIT = "Dirección General del Catastro"
MUNICIPALITY_RE = re.compile(r"^\d{5}$")
KIND = {"1_residential": "residential", "2_agriculture": "industrial", "3_industrial": "industrial",
        "4_1_office": "office", "4_2_retail": "commercial", "4_3_publicServices": "civic"}
REPLACED_SHARE = 0.3   # an OSM building this much covered by Catastro ones is the same building
MERGE_GAP = 0.05       # metres: parts closer than this touch
MIN_WIDTH = 1.2        # metres: thinner leftovers of a road cut are dropped


def cache_dir(out: Path) -> Path:
    return Path(out) / "source" / "catastro"


def zip_url(feed: bytes, municipality: str) -> str:
    """The municipality's zip in its province's ATOM feed."""
    for el in ET.fromstring(feed).iter():
        href = el.get("href", "")
        if f"/{municipality}-" in href and href.endswith(".zip"):
            return urllib.parse.quote(href, safe=":/%")
    raise LookupError(f"the Catastro lists no municipality {municipality}")


def download(out: Path, municipalities: list[str]) -> list[Path]:
    paths = []
    for m in municipalities:
        if not MUNICIPALITY_RE.match(m):
            raise ValueError(f"a Catastro municipality code is 5 digits, not {m!r}")
        url = zip_url(osm._get(FEED_URL.format(province=m[:2])), m)
        data = osm._get(url, timeout=600)
        cache_dir(out).mkdir(parents=True, exist_ok=True)
        (cache_dir(out).parent / ".gdignore").write_text("", encoding="utf-8")
        path = cache_dir(out) / f"{m}.zip"
        path.write_bytes(data)
        paths.append(path)
    return paths


def _local(tag: str) -> str:
    return tag.rsplit("}", 1)[-1]


def _features(stream: io.BufferedIOBase):
    """(localId, {tag: text}, srsName, [exterior ring as flat floats]) of every feature in a GML file."""
    for _, el in ET.iterparse(stream):
        if _local(el.tag) != "featureMember":
            continue
        values, rings, srs, local_id = {}, [], "", ""
        for e in el.iter():
            tag = _local(e.tag)
            srs = e.get("srsName", srs)
            if tag == "localId":
                local_id = (e.text or "").strip()
            elif tag in ("currentUse", "numberOfFloorsAboveGround"):
                values[tag] = (e.text or "").strip()
            elif tag == "exterior":
                for p in e.iter():
                    if _local(p.tag) == "posList":
                        rings.append([float(v) for v in (p.text or "").split()])
        el.clear()
        yield local_id, values, srs, rings


def read(path: Path) -> list[dict]:
    """[{ref, floors, use, ring: [(lat, lon), ...]}] of a municipality's zip."""
    with zipfile.ZipFile(path) as z:
        names = {n.lower().rsplit(".", 2)[-2]: n for n in z.namelist() if n.lower().endswith(".gml")}
        if "building" not in names or "buildingpart" not in names:
            raise ValueError(f"{path} is not a Catastro buildings zip")
        with z.open(names["building"]) as f:
            use = {ref: values.get("currentUse", "") for ref, values, _, _ in _features(f)}
        out, transforms = [], {}
        with z.open(names["buildingpart"]) as f:
            for local_id, values, srs, rings in _features(f):
                floors = int(values.get("numberOfFloorsAboveGround") or 0)
                if floors <= 0 or not rings:
                    continue
                code = int(re.split(r"[:/]+", srs)[-1])
                if code not in transforms:
                    transforms[code] = Transformer.from_crs(code, 4326, always_xy=True)
                ref = local_id.split("_part")[0]
                for ring in rings:
                    lons, lats = transforms[code].transform(ring[0::2], ring[1::2])
                    out.append({"ref": ref, "floors": floors, "use": use.get(ref, ""), "ring": list(zip(lats, lons))})
    return out


def _polygons(geom) -> list[Polygon]:
    if geom.geom_type == "Polygon":
        return [] if geom.is_empty else [geom]
    return [p for g in getattr(geom, "geoms", []) for p in _polygons(g)]


def footprints(ctx: dict, parts: list[dict]) -> list[tuple[str, int, str, Polygon]]:
    """(ref, floors, use, polygon in metres) inside the bounds, touching equal parts of a building merged."""
    groups: dict = defaultdict(list)
    proj = ctx["proj"]
    for p in parts:
        if len(p["ring"]) < 4:
            continue
        poly = Polygon([proj.to_xz(lat, lon) for lat, lon in p["ring"]])
        groups[(p["ref"], p["floors"], p["use"])].append(poly if poly.is_valid else poly.buffer(0))
    out = []
    for (ref, floors, use), polys in sorted(groups.items()):
        merged = unary_union([p.buffer(MERGE_GAP, join_style="mitre") for p in polys]).buffer(-MERGE_GAP, join_style="mitre")
        for poly in _polygons(merged):
            poly = Polygon(poly.exterior)  # the game has no holes in buildings
            if poly.area >= MIN_AREA and ctx["bounds_box"].contains(poly.centroid):
                out.append((ref, floors, use, poly))
    return out


def _off_roads(poly: Polygon, roads: list, tree: STRtree) -> list[Polygon]:
    hits = [roads[i] for i in tree.query(poly, predicate="intersects")]
    if not hits:
        return [poly]
    rest = poly.difference(unary_union(hits))
    return [Polygon(p.exterior) for p in _polygons(rest)
            if p.area >= MIN_AREA and not p.buffer(-MIN_WIDTH / 2).is_empty]


def run(ctx: dict) -> None:
    zips = sorted(cache_dir(ctx["out"]).glob("*.zip"))
    if not zips:
        return
    found = footprints(ctx, [p for z in zips for p in read(z)])
    if not found:
        ctx.setdefault("log", []).append("warning: the Catastro files hold no buildings inside this area")
        return

    osm_buildings = ctx["base"]["buildings"]
    tree = STRtree([poly for *_, poly in found])
    names: dict[int, str] = {}
    civic: set[int] = set()
    kept = []
    for b in osm_buildings:
        old = Polygon(b["footprint"]).buffer(0)
        overlaps = {int(i): old.intersection(found[i][3]).area for i in tree.query(old, predicate="intersects")}
        overlaps = {i: a for i, a in overlaps.items() if a > 1.0}
        if sum(overlaps.values()) < old.area * REPLACED_SHARE:
            kept.append(b)
            continue
        if b.get("name"):
            names[max(overlaps, key=overlaps.get)] = b["name"]
        if b["kind"] == "civic":
            civic.update(overlaps)

    roads = [LineString(r["points"]).buffer(r["width"] / 2.0, quad_segs=2)
             for r in ctx["base"]["roads"] if r["kind"] in DRIVABLE]
    road_tree = STRtree(roads)
    out, count = [], defaultdict(int)
    for i, (ref, floors, use, poly) in enumerate(found):
        kind = "civic" if i in civic else KIND.get(use, "residential")
        pieces = sorted(_off_roads(poly, roads, road_tree), key=lambda p: -p.area)
        for j, piece in enumerate(pieces):
            coords = list(piece.simplify(0.25).exterior.coords)[:-1]
            if len(coords) < 3:
                continue
            count[ref] += 1
            b = {"id": f"c{ref}.{count[ref]}", "kind": kind, "height": height(kind, {"building:levels": floors}),
                 "footprint": [[round(x, 2), round(z, 2)] for x, z in coords]}
            if j == 0 and i in names:
                b["name"] = names[i]
            out.append(b)
    ctx["base"]["buildings"] = kept + out
    ctx.setdefault("credits", []).append(CREDIT)
    ctx.setdefault("log", []).append(f"Catastro: {len(out)} buildings, {len(kept)} of {len(osm_buildings)} OSM ones kept")
