"""Port Bruma: the invented city that comes with the game (`citygen bruma`, cities/bruma).

Nothing here comes from a real map. It is written with the same writer as generated cities, and is deterministic:
the same code writes the same files. About 1.5 x 1.3 km (x east, z south):

    north       farmland behind the ring highway and the railway
    north-east  the industrial estate
    centre      downtown towers, the river with its bridges, parks and the tram avenue
    south-west  the old town: a square, narrow lanes hung with lanterns
    south       the promenade, the piers and the sea

It has at least one anchor of every kind the game and its missions know (ANCHOR_TYPES). Story missions name some
by id (cities/bruma/missions/), so keep the ids when moving things.
"""
from __future__ import annotations

import random
from pathlib import Path

from shapely.geometry import box

from citygen import graph
from citygen.package import write_package
from citygen.steps import props
from citygen.steps.write import density, split

BOUNDS = {"min": [-768.0, -640.0], "max": [768.0, 640.0]}
WIDTH = {"highway": 22.0, "avenue": 14.0, "street": 10.0, "alley": 5.0, "path": 4.0}
SIDEWALK = 4.0

# The street grid: north-south lines (x) and east-west lines (z). Roads are cut at every crossing.
XS = [-600.0, -480.0, -360.0, -240.0, -120.0, 40.0, 200.0, 300.0, 440.0, 600.0]
ZS = [-320.0, -200.0, -100.0, 0.0, 100.0, 200.0, 300.0, 390.0]
RIVER = (225.0, 275.0)                  # x of its banks; the riverside streets are XS 200 and 300
BRIDGE_Z = [-200.0, 0.0, 200.0, 390.0]  # the east-west streets that cross it
COAST = 430.0
RAIL_Z = -370.0
RING_N, RING_W, RING_E = -430.0, -690.0, 690.0
PIERS = [-420.0, -240.0, -60.0]

AVENUES_X = {-120.0: "Avenida del Faro", 440.0: "Avenida de las Grúas"}
AVENUES_Z = {0.0: "Gran Vía de la Bruma", 390.0: "Paseo Marítimo"}
STREETS_X = {-600.0: "Calle del Poniente", -480.0: "Calle de la Era", -360.0: "Calle Cordeleros", -240.0: "Calle del Reloj",
             40.0: "Calle Mayor", 200.0: "Ribera Oeste", 300.0: "Ribera Este", 600.0: "Calle del Levante"}
STREETS_Z = {-320.0: "Calle de la Estación", -200.0: "Calle de los Olmos", -100.0: "Calle Imprenta",
             100.0: "Calle del Pozo", 200.0: "Calle de las Redes", 300.0: "Calle Salazones"}

PARKS = [(-120.0, 40.0, 100.0, 200.0), (40.0, 200.0, -320.0, -200.0), (40.0, 200.0, -200.0, -100.0)]  # x0 x1 z0 z1
SQUARE = (-480.0, -360.0, 100.0, 200.0)  # the old town's plaza
OLD_TOWN = (-600.0, -240.0, 0.0, 390.0)

SIGNS = ["BAKERY", "BUTCHER", "CAFE", "BAR", "MARKET", "FLOWERS", "BOOKS", "PHARMACY", "BIKES", "FRUIT", "SHOES",
         "ICE CREAM", "FASHION", "PHONES", "TOOLS", "PETS"]


def _inside(rect, x: float, z: float) -> bool:
    return rect[0] <= x <= rect[1] and rect[2] <= z <= rect[3]


def _road(kind: str, a, b, name: str = "", bridge: bool = False) -> dict:
    out = {"kind": kind, "width": WIDTH[kind], "points": [list(a), list(b)]}
    if name:
        out["name"] = name
    if bridge:
        out["bridge"] = True
    return out


def _chain(out: list, kind: str, points: list, name: str) -> None:
    """One road from point to point, so every point can be a junction."""
    for a, b in zip(points, points[1:]):
        bridge = a[1] == b[1] and {a[0], b[0]} == {200.0, 300.0}
        out.append(_road(kind, a, b, name, bridge))


def roads() -> list[dict]:
    out: list[dict] = []
    # The grid.
    for x in XS:
        kind, name = ("avenue", AVENUES_X[x]) if x in AVENUES_X else ("street", STREETS_X[x])
        _chain(out, kind, [(x, z) for z in ZS], name)
    for z in ZS:
        kind, name = ("avenue", AVENUES_Z[z]) if z in AVENUES_Z else ("street", STREETS_Z[z])
        if z in BRIDGE_Z:
            _chain(out, kind, [(x, z) for x in XS], name)
        else:
            _chain(out, kind, [(x, z) for x in XS if x <= 200.0], name)
            _chain(out, kind, [(x, z) for x in XS if x >= 300.0], name)
    # The ring highway: north, west and east, closed to the south by the promenade.
    links_n = [-480.0, -120.0, 440.0]
    _chain(out, "highway", [(x, RING_N) for x in sorted([RING_W, *links_n, 200.0, 300.0, RING_E])], "Ronda Norte")
    links = [-200.0, 0.0, 200.0]
    for x, name in ((RING_W, "Ronda Oeste"), (RING_E, "Ronda Este")):
        _chain(out, "highway", [(x, z) for z in [RING_N, *links, 390.0]], name)
    _chain(out, "avenue", [(RING_W, 390.0), (-600.0, 390.0)], AVENUES_Z[390.0])
    _chain(out, "avenue", [(600.0, 390.0), (RING_E, 390.0)], AVENUES_Z[390.0])
    for z in links:
        out.append(_road("street", (RING_W, z), (-600.0, z), STREETS_Z.get(z, AVENUES_Z.get(z, ""))))
        out.append(_road("street", (600.0, z), (RING_E, z), STREETS_Z.get(z, AVENUES_Z.get(z, ""))))
    for x in links_n:
        out.append(_road("street", (x, RING_N), (x, -320.0), "Camino de la Ronda"))
    # Farm tracks.
    _chain(out, "alley", [(-480.0, RING_N), (-480.0, -540.0)], "Camino de la Huerta")
    _chain(out, "alley", [(-120.0, RING_N), (-120.0, -540.0)], "Camino del Molino")
    _chain(out, "alley", [(-640.0, -540.0), (-480.0, -540.0), (-120.0, -540.0), (120.0, -540.0)], "Vereda Alta")
    # Old town: pedestrian lanes through the middle of its blocks.
    for i, z in enumerate([50.0, 250.0]):
        _chain(out, "path", [(-600.0, z), (-480.0, z), (-360.0, z), (-240.0, z)],
               ["Pasaje de los Faroles", "Pasaje del Gato"][i])
    # The piers.
    for i, x in enumerate(PIERS):
        out.append({"kind": "path", "width": 12.0, "points": [[x, 390.0], [x, 540.0]], "name": f"Muelle {i + 1}"})
    return out


def areas() -> list[dict]:
    def rect(x0, z0, x1, z1):
        return [[x0, z0], [x1, z0], [x1, z1], [x0, z1]]

    out = [
        {"kind": "water", "polygon": rect(BOUNDS["min"][0], COAST, BOUNDS["max"][0], BOUNDS["max"][1])},
        {"kind": "water", "polygon": rect(RIVER[0], BOUNDS["min"][1], RIVER[1], COAST)},
        {"kind": "plaza", "polygon": rect(SQUARE[0] + 9, SQUARE[2] + 9, SQUARE[1] - 9, SQUARE[3] - 9)},
    ]
    for x0, x1, z0, z1 in PARKS:
        out.append({"kind": "park", "polygon": rect(x0 + 10, z0 + 10, x1 - 10, z1 - 10)})
    # Fields.
    for x0, x1 in ((-750.0, -500.0), (-460.0, -140.0), (-100.0, 200.0), (300.0, 750.0)):
        out.append({"kind": "park", "polygon": rect(x0, -630.0, x1, -560.0)})
    return out


def _district(x: float, z: float) -> str:
    if _inside(OLD_TOWN, x, z):
        return "old"
    if x > 300.0 and z < -100.0:
        return "industrial"
    if -240.0 <= x <= 200.0 and -200.0 <= z <= 200.0:
        return "downtown"
    if z > 300.0:
        return "front"
    return "homes"


def _half(line: float, table: dict) -> float:
    return WIDTH["avenue" if line in table else "street"] / 2.0


def _building(kind: str, x0: float, z0: float, x1: float, z1: float, height: float) -> dict:
    return {"kind": kind, "height": round(height, 1),
            "footprint": [[round(x0, 2), round(z0, 2)], [round(x1, 2), round(z0, 2)],
                          [round(x1, 2), round(z1, 2)], [round(x0, 2), round(z1, 2)]]}


def _awning(rng: random.Random, x: float, z: float, heading: float, label: str) -> dict:
    return {"type": "awning", "position": [round(x, 2), round(z, 2)], "heading_deg": heading,
            "width": round(rng.uniform(3.0, 5.0), 1), "label": label,
            "color": props.AWNING_COLORS[rng.randrange(len(props.AWNING_COLORS))]}


def blocks(rng: random.Random) -> tuple[list[dict], list[dict]]:
    """(buildings, awnings) of every block of the grid."""
    out: list[dict] = []
    awnings: list[dict] = []
    heights = {"old": (6, 10), "downtown": (14, 28), "industrial": (6, 10), "homes": (8, 17), "front": (6, 12)}
    kinds = {"old": ["residential", "residential", "commercial"], "downtown": ["office", "office", "commercial"],
             "industrial": ["industrial"], "homes": ["residential", "residential", "residential", "commercial"],
             "front": ["commercial", "residential"]}
    shops = {"old": 0.6, "downtown": 0.4, "industrial": 0.0, "homes": 0.15, "front": 0.7}
    for bx0, bx1 in zip(XS, XS[1:]):
        if bx0 == 200.0:
            continue  # the river
        for bz0, bz1 in zip(ZS, ZS[1:]):
            cx, cz = (bx0 + bx1) / 2, (bz0 + bz1) / 2
            if any(_inside(p, cx, cz) for p in PARKS) or _inside(SQUARE, cx, cz):
                continue
            district = _district(cx, cz)
            x0 = bx0 + _half(bx0, AVENUES_X) + SIDEWALK
            x1 = bx1 - _half(bx1, AVENUES_X) - SIDEWALK
            z0 = bz0 + _half(bz0, AVENUES_Z) + SIDEWALK
            z1 = bz1 - _half(bz1, AVENUES_Z) - SIDEWALK
            if district == "old":  # the lantern lane splits the block in two
                lane = bz0 + 50.0
                rows = [(z0, lane - 4.0), (lane + 4.0, z1)] if lane < z1 else [(z0, z1)]
                lot, gap = 22.0, 0.6
            else:
                gap = 8.0 if district == "industrial" else 4.0
                mid = (z0 + z1) / 2
                rows = [(z0, mid - gap / 2), (mid + gap / 2, z1)] if z1 - z0 > 50 else [(z0, z1)]
                lot = {"downtown": 36.0, "industrial": 52.0, "homes": 28.0, "front": 26.0}[district]
            count = max(1, round((x1 - x0) / lot))
            step = (x1 - x0) / count
            for r, (rz0, rz1) in enumerate(rows):
                if rz1 - rz0 < 8.0:
                    continue
                for i in range(count):
                    lx0, lx1 = x0 + step * i + (gap / 2 if i else 0), x0 + step * (i + 1) - (gap / 2 if i < count - 1 else 0)
                    if district in ("homes", "industrial") and rng.random() < 0.12:
                        continue  # a yard
                    low, high = heights[district]
                    kind = rng.choice(kinds[district])
                    out.append(_building(kind, lx0, rz0, lx1, rz1, rng.uniform(low, high)))
                    if rng.random() < shops[district]:
                        north = r == 0  # the north row faces the street (or lane) to its north
                        awnings.append(_awning(rng, (lx0 + lx1) / 2, rz0 - 0.05 if north else rz1 + 0.05,
                                               0.0 if north else 180.0, rng.choice(SIGNS)))
    # Farmhouses and barns along the tracks.
    for x, z, w, d, h, kind in [(-600, -520, 22, 14, 6, "residential"), (-560, -520, 18, 20, 9, "industrial"),
                                (-300, -520, 26, 14, 7, "industrial"), (-240, -522, 16, 12, 6, "residential"),
                                (40, -520, 30, 16, 8, "industrial"), (90, -520, 14, 12, 6, "residential")]:
        out.append(_building(kind, x - w / 2, z - d / 2, x + w / 2, z + d / 2, h))
    return out, awnings


def lanterns() -> list[dict]:
    out = []
    n = 0
    for z in [50.0, 250.0]:
        x = -590.0
        while x < -240.0:
            if all(abs(x - s) > 9.0 for s in XS):
                out.append({"type": "lantern", "position": [x, z], "heading_deg": 90.0, "width": WIDTH["path"],
                            "color": props.LANTERN_COLORS[n % len(props.LANTERN_COLORS)]})
                n += 1
            x += 22.0
    return out


def signals() -> list[list[float]]:
    """Traffic lights where the avenues cross the downtown streets."""
    pts = [[-120.0, z] for z in (-200.0, -100.0, 0.0, 100.0, 200.0, 300.0)]
    pts += [[x, 0.0] for x in (-360.0, -240.0, 40.0, 440.0)]
    pts += [[440.0, z] for z in (-200.0, 200.0)]
    return pts


def crossings() -> list[dict]:
    out = []
    for x, z in signals():
        for dx, dz in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            vertical = dx == 0  # the arm runs north-south
            own = _half(x, AVENUES_X) if vertical else _half(z, AVENUES_Z)
            cross = _half(z, AVENUES_Z) if vertical else _half(x, AVENUES_X)
            out.append({"type": "crossing", "position": [x + dx * (cross + 3.0), z + dz * (cross + 3.0)],
                        "heading_deg": 0.0 if vertical else 90.0, "width": own * 2})
    return out


def rails() -> list[dict]:
    return [
        {"id": "rail1", "kind": "rail", "points": [[BOUNDS["min"][0], RAIL_Z], [BOUNDS["max"][0], RAIL_Z]]},
        {"id": "tram1", "kind": "tram", "points": [[-600.0, 0.0], [600.0, 0.0]]},
    ]


def ramps() -> list[dict]:
    return [
        {"id": "ramp1", "position": [-690.0, -100.0], "heading_deg": 0.0, "length": 18.0, "width": 10.0, "height": 3.0},
        {"id": "ramp2", "position": [690.0, 100.0], "heading_deg": 180.0, "length": 16.0, "width": 9.0, "height": 2.4},
        {"id": "ramp3", "position": [520.0, -430.0], "heading_deg": 90.0, "length": 16.0, "width": 9.0, "height": 2.6},
        {"id": "ramp4", "position": [-60.0, 470.0], "heading_deg": 180.0, "length": 12.0, "width": 7.0, "height": 1.8},
    ]


def _anchor(anchor_id: str, kind: str, name: str, x: float, z: float, **extra) -> dict:
    return {"id": anchor_id, "type": kind, "name": name, "position": [x, z], **extra}


def anchors() -> list[dict]:
    """On the sidewalks (a street's centre line +/- 7 m, an avenue's +/- 9 m), so nobody is inside a wall."""
    a = _anchor
    return [
        a("police_central", "police", "Comisaría Central", 31.0, -50.0),
        a("police_east", "police", "Comisaría del Puerto", 431.0, 250.0),
        a("hospital", "hospital", "Hospital de la Bruma", -247.0, -150.0),
        a("fire", "fire_station", "Parque de Bomberos", 307.0, -60.0),
        a("fuel_west", "fuel", "Gasolinera Poniente", -607.0, -150.0),
        a("fuel_east", "fuel", "Gasolinera Levante", 607.0, 60.0),
        a("fuel_north", "fuel", "Gasolinera Ronda", -113.0, -360.0),
        a("respray_old", "respray", "Chapa y Pintura Cordeleros", -367.0, -60.0),
        a("respray_east", "respray", "Pinturas Levante", 593.0, 150.0),
        a("garage_north", "garage", "Taller Estación", 449.0, -260.0),
        a("garage_river", "garage", "Taller Ribera", 193.0, 250.0),
        a("market", "market", "Mercado de Abastos", -247.0, 150.0),
        a("docks", "harbour", "Lonja del Puerto", -240.0, 399.0),
        a("warehouse", "harbour", "Muelle de Carga", -66.0, 470.0),
        a("shop_old", "shop", "Ultramarinos", -473.0, 270.0),
        a("shop_down", "shop", "Bazar Central", -111.0, -40.0),
        a("shop_east", "shop", "Ferretería", 307.0, 150.0),
        a("shop_north", "shop", "Economato", -487.0, -260.0),
        a("toyshop", "toyshop", "Juguetes Cometa", 47.0, 60.0),
        a("bar_faro", "bar", "Bar El Faro", -129.0, 250.0),
        a("bar_redes", "bar", "Taberna Las Redes", -420.0, 207.0),
        a("butcher", "butcher", "Carnicería Don Lino", -367.0, 150.0),
        a("farm_huerta", "farm", "Finca La Huerta", -473.0, -500.0),
        a("farm_molino", "farm", "Finca El Molino", -113.0, -505.0),
        a("dealer", "dealer", "Coches Bruma", 449.0, 60.0),
        a("home_flat", "safehouse", "Ático de la Calle Mayor", 33.0, 55.0),
        a("home_loft", "safehouse", "Loft Cordeleros", -353.0, 340.0, price=2500, slots=3),
        a("home_villa", "safehouse", "Villa del Levante", 607.0, -150.0, price=8000, slots=5),
        a("phone_square", "payphone", "Cabina de la Plaza", -473.0, 93.0),
        a("phone_mayor", "payphone", "Cabina de la Calle Mayor", 33.0, 9.0),
        a("phone_north", "payphone", "Cabina de la Estación", -233.0, -313.0),
        a("phone_port", "payphone", "Cabina del Puerto", -360.0, 399.0),
        a("phone_east", "payphone", "Cabina de las Grúas", 431.0, -107.0),
    ]


def build_city() -> dict:
    """The whole city as one dict, before it is cut into chunks."""
    rng = random.Random(11)
    buildings, awnings = blocks(rng)
    city = {
        "roads": roads(),
        "buildings": buildings,
        "areas": areas(),
        "ramps": ramps(),
        "rails": rails(),
        "bounds": BOUNDS,
    }
    bounds_box = box(*BOUNDS["min"], *BOUNDS["max"])
    city["props"] = props.generate({"osm": {"elements": []}, "base": city, "bounds_box": bounds_box})
    city["props"] += awnings + lanterns() + crossings()
    return city


def generate(out: Path) -> list[Path]:
    data = build_city()
    chunks, bounds = split(data)
    manifest = {
        "id": "bruma",
        "name": "Port Bruma",
        "attribution": "Invented city (no map data)",
        "bounds": BOUNDS,
        "chunk_size": 256.0,
        "chunks": [{"id": cid, "file": f"chunks/{cid}.json", "bounds": bounds[cid], **density(chunks[cid])}
                   for cid in sorted(chunks)],
        # On the avenue outside the first safehouse's quarter, facing north.
        "spawn": {"position": [40.0, 1.0, 40.0], "heading_deg": 0.0},
        "anchors": anchors(),
    }
    return write_package(Path(out), manifest, chunks, graph.build(data["roads"], signals()))
