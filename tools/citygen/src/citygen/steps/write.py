"""Stage 8: writes the package: city.json plus one file per 256 m chunk (only chunks with content).

Roads and areas are clipped at chunk edges (a long avenue spans many chunks); buildings, ramps belong to the
chunk holding their centre, so none is ever split. Feature ids are kept so the editor can find them again.
"""
from __future__ import annotations

import math

from shapely.geometry import LineString, Polygon, box

from citygen import graph
from citygen.osm import ATTRIBUTION
from citygen.package import write_package

CHUNK_SIZE = 256.0


def _r(coords) -> list[list[float]]:
    return [[round(x, 2), round(z, 2)] for x, z in coords]


def chunk_of(ix0: float, iz0: float, x: float, z: float) -> tuple[int, int]:
    return int(math.floor((x - ix0) / CHUNK_SIZE)), int(math.floor((z - iz0) / CHUNK_SIZE))


def split(city: dict) -> tuple[dict, dict]:
    """(chunks, chunk_bounds) for a merged city dict."""
    (x0, z0), (x1, z1) = city["bounds"]["min"], city["bounds"]["max"]
    nx, nz = max(1, math.ceil((x1 - x0) / CHUNK_SIZE)), max(1, math.ceil((z1 - z0) / CHUNK_SIZE))
    chunks: dict[str, dict] = {}
    bounds: dict[str, dict] = {}

    def cell(i: int, j: int) -> dict:
        cid = f"{i}_{j}"
        if cid not in chunks:
            chunks[cid] = {"roads": [], "buildings": [], "ramps": [], "areas": [], "props": [], "rails": []}
            bx, bz = x0 + i * CHUNK_SIZE, z0 + j * CHUNK_SIZE
            bounds[cid] = {"min": [round(bx, 2), round(bz, 2)],
                           "max": [round(min(bx + CHUNK_SIZE, x1), 2), round(min(bz + CHUNK_SIZE, z1), 2)]}
        return chunks[cid]

    def clamp(i: int, j: int) -> tuple[int, int]:
        return min(max(i, 0), nx - 1), min(max(j, 0), nz - 1)

    for b in city.get("buildings", []):
        c = Polygon(b["footprint"]).centroid
        cell(*clamp(*chunk_of(x0, z0, c.x, c.y)))["buildings"].append(b)
    for r in city.get("ramps", []):
        cell(*clamp(*chunk_of(x0, z0, *r["position"])))["ramps"].append(
            {k: r[k] for k in ("position", "heading_deg", "length", "width", "height") if k in r} | {"id": r.get("id", "")})
    for p in city.get("props", []):
        cell(*clamp(*chunk_of(x0, z0, *p["position"])))["props"].append(p)
    for i in range(nx):
        for j in range(nz):
            cbox = box(x0 + i * CHUNK_SIZE, z0 + j * CHUNK_SIZE, x0 + (i + 1) * CHUNK_SIZE, z0 + (j + 1) * CHUNK_SIZE)
            for r in city.get("roads", []):
                line = LineString(r["points"])
                if not line.intersects(cbox):
                    continue
                part = line.intersection(cbox)
                parts = [part] if part.geom_type == "LineString" else list(getattr(part, "geoms", []))
                for p in parts:
                    if p.geom_type == "LineString" and p.length > 0.5:
                        cell(i, j)["roads"].append({**r, "points": _r(p.coords)})
            for r in city.get("rails", []):
                line = LineString(r["points"])
                if not line.intersects(cbox):
                    continue
                part = line.intersection(cbox)
                parts = [part] if part.geom_type == "LineString" else list(getattr(part, "geoms", []))
                for p in parts:
                    if p.geom_type == "LineString" and p.length > 0.5:
                        cell(i, j)["rails"].append({**r, "points": _r(p.coords)})
            for a in city.get("areas", []):
                poly = Polygon(a["polygon"]).buffer(0)
                if not poly.intersects(cbox):
                    continue
                part = poly.intersection(cbox)
                parts = [part] if part.geom_type == "Polygon" else list(getattr(part, "geoms", []))
                for p in parts:
                    if p.geom_type == "Polygon" and p.area > 1.0:
                        cell(i, j)["areas"].append({**a, "polygon": _r(list(p.exterior.coords)[:-1])})
    if not chunks:
        cell(0, 0)
    return chunks, bounds


def density(chunk: dict, size: float = CHUNK_SIZE) -> dict:
    """How busy a chunk is (built-up share of its ground, 0..1) and how industrial (share of built area)."""
    built = 0.0
    industrial = 0.0
    for b in chunk.get("buildings", []):
        a = Polygon(b["footprint"]).area
        built += a
        if b.get("kind") == "industrial":
            industrial += a
    return {"density": round(min(1.0, max(0.05, built / (size * size) * 1.5)), 2),
            "industrial": round(industrial / built, 2) if built > 0 else 0.0}


def run(ctx: dict) -> None:
    city_data = ctx["city_data"]
    chunks, bounds = split(city_data)
    city = {
        "id": city_data["id"],
        "name": city_data["name"],
        "attribution": city_data.get("attribution", ATTRIBUTION),
        "bounds": city_data["bounds"],
        "chunk_size": CHUNK_SIZE,
        "chunks": [{"id": cid, "file": f"chunks/{cid}.json", "bounds": bounds[cid], **density(chunks[cid])} for cid in sorted(chunks)],
        "spawn": city_data["spawn"],
        "anchors": [{k: a[k] for k in ("id", "type", "name", "position", "price", "slots") if k in a} for a in city_data.get("anchors", [])],
    }
    if city_data.get("source"):
        city["source"] = city_data["source"]
    road_graph = graph.build(city_data.get("roads", []), city_data.get("signals", []))
    ctx["written"] = write_package(ctx["out"], city, chunks, road_graph)
    ctx["counts"] = {"chunks": len(chunks), "lanes": len(road_graph["edges"]), **{k: len(city_data.get(k, [])) for k in ("roads", "buildings", "areas", "anchors", "ramps", "props")}}
