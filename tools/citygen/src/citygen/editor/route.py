"""The editor's mission route: where each objective of a mission happens, the drive between them and whether the
time limits are fair. Places resolve as in `core/missions/places.gd` (`resolve`, `crew_homes`); the game's "auto"
limit is `core/missions/objectives.gd` `auto_time`. Change them together. Positions are metres [x, z].

    POST /api/route      {pack, id, overrides?}: the steps of one mission on the city as edited (overrides in lat/lon)

The estimate drives the roads keeping to one-way streets; the game's own limit, like its GPS, ignores them.
Random places (road points) are only known in play: they are reported as a range, with no route.
"""
from __future__ import annotations

import heapq
import math
from pathlib import Path

from citygen import graph as graph_mod
from citygen import overrides
from citygen.editor import places
from citygen.editor.module import CityRef, Module
from citygen.editor.packs import PackStore

DRIVE_SPEED = 8.0   # m/s, core/missions/objectives.gd
LONG_LEG = 1000.0   # metres
FAR = 300.0         # core/missions/places.gd


def time_for(metres: float) -> int:
    return math.ceil(metres / DRIVE_SPEED * 1.4 + 20.0)


class Network:
    """Shortest paths over the traffic graph."""

    def __init__(self, roads: list[dict]):
        g = graph_mod.build(roads)
        self.nodes, self.edges = g["nodes"], g["edges"]

    def nearest(self, p) -> int:
        return min(range(len(self.nodes)), key=lambda i: math.dist(p, self.nodes[i]))

    def path(self, a, b, one_way: bool) -> tuple[float, list] | None:
        """(metres, points) from the junction nearest `a` to the one nearest `b`; straight x1.3 when they share it,
        None when no road leads there."""
        straight = (math.dist(a, b) * 1.3, [list(a), list(b)])
        if not self.nodes:
            return straight
        start, goal = self.nearest(a), self.nearest(b)
        if start == goal:
            return straight
        out: dict[int, list] = {}
        for e in self.edges:
            length = sum(math.dist(p, q) for p, q in zip(e["points"], e["points"][1:]))
            out.setdefault(e["a"], []).append((e["b"], length, e["points"]))
            if not (one_way and e["oneway"]):
                out.setdefault(e["b"], []).append((e["a"], length, e["points"][::-1]))
        best, came, todo = {start: 0.0}, {}, [(0.0, start)]
        while todo:
            cost, n = heapq.heappop(todo)
            if n == goal:
                points: list = []
                while n != start:
                    n, leg = came[n]
                    points = leg + points
                return cost, [list(a)] + points + [list(b)]
            if cost > best[n]:
                continue
            for nxt, length, leg in out.get(n, []):
                if cost + length < best.get(nxt, math.inf):
                    best[nxt], came[nxt] = cost + length, (n, leg)
                    heapq.heappush(todo, (cost + length, nxt))
        return None


def crew_homes(crews: list[dict], anchors: list[dict], spawn) -> dict[str, list]:
    """{crew id: the position of its home's point}; a crew with none gets a road point in play."""
    by_id = {a["id"]: a for a in anchors}
    out, taken = {}, []
    for c in crews:
        if a := by_id.get(c.get("anchor")):
            out[c["id"]] = a["position"]
            taken.append(a["position"])
    for c in crews:
        for t in [] if c["id"] in out else c.get("home", []):
            found = [a["position"] for a in anchors if a["type"] == t and a["position"] not in taken]
            if found:
                out[c["id"]] = min(found, key=lambda p: math.dist(p, spawn))
                taken.append(out[c["id"]])
                break
    return out


def resolve(spec: dict, anchors: list[dict], homes: dict, here) -> dict:
    """{mode: point | type | road | missing, at: [x, z] | None, range?} for a place, from `here`."""
    road = lambda lo, hi: {"mode": "road", "at": None, "range": [lo, hi]}  # noqa: E731
    if "crew_home" in spec:
        at = homes.get(spec["crew_home"])
        return {"mode": "point", "at": at} if at else road(120, 300)
    for a in anchors:
        if a["id"] == spec.get("anchor"):
            return {"mode": "point", "at": a["position"]}
    if "road" in spec:
        return road(spec["road"].get("min", 100), spec["road"].get("max", 400))
    for t in list(spec.get("type", [])) + list(spec.get("fallback", [])):
        if t == "road":
            return road(150, 400)
        found = sorted((a["position"] for a in anchors if a["type"] == t), key=lambda p: math.dist(p, here))
        if found:
            far = [p for p in found if math.dist(p, here) >= FAR]
            pick = spec.get("pick", "nearest")
            return {"mode": "type", "at": (far[0] if far else found[-1]) if pick == "far" else found[0]}
    return {"mode": "missing", "at": None}


def route(mission: dict, manifest: dict, city: dict) -> dict:
    """{start, steps: [{n, type, text, mode, at, path, distance, estimate, limit, range, flags}]}."""
    anchors = city.get("anchors", [])
    spawn = [city["spawn"]["position"][0], city["spawn"]["position"][2]]
    homes = crew_homes(manifest.get("crews", []), anchors, spawn)
    net = Network(city.get("roads", []))
    roads = places.Roads(city.get("roads", []))
    here = spawn
    if mission.get("giver") == "boss" and mission.get("crew") in homes:
        here = homes[mission["crew"]]
    elif mission.get("giver") == "payphone":
        phones = [a["position"] for a in anchors if a["type"] == "payphone"]
        here = min(phones, key=lambda p: math.dist(p, spawn)) if phones else [spawn[0] + 12, spawn[1]]
    here = roads.snap(here)
    start, lost, steps = here, False, []
    for n, o in enumerate(mission.get("objectives", []), 1):
        kind, spec = o.get("type"), o.get("place")
        step = {"n": n, "type": kind, "text": o.get("text", ""), "mode": "none", "at": None, "path": [], "distance": None,
                "estimate": None, "limit": None, "range": None, "flags": []}
        clocked = kind in ("defend", "survive")  # their clock is `seconds`, and running it out passes
        time = o.get("time", o.get("seconds") if clocked else None)
        step["limit"] = time if isinstance(time, (int, float)) else None
        if spec:
            found = resolve(spec, anchors, homes, here)
            step.update(mode=found["mode"], range=found.get("range"))
            if found["mode"] == "missing":
                step["flags"].append("no such place in this city")
        elif kind == "talk":
            step["mode"] = "phone"
        if spec and found["at"]:
            step["at"] = target = roads.snap(found["at"])
            if lost:
                step["flags"].append("starts from a random spot: distance unknown")
            else:
                legal = net.path(here, target, one_way=True)
                if legal is None:
                    step["flags"].append("no road leads there keeping to one-way streets")
                    legal = net.path(here, target, one_way=False)
                if legal is None:
                    step["flags"].append("no road leads there at all")
                else:
                    step["distance"], step["path"] = round(legal[0]), legal[1]
                    step["estimate"] = time_for(legal[0])
                    if time == "auto":
                        game = net.path(here, target, one_way=False)
                        step["limit"] = time_for(game[0] if game else math.dist(here, target) * 1.3)
                    if legal[0] > LONG_LEG:
                        step["flags"].append(f"long: {legal[0] / 1000:.1f} km")
            here, lost = target, False
        elif spec and found["mode"] == "road":
            lost = True
        elif kind in ("race", "rivals") and o.get("need_car"):
            step["distance"] = round(o.get("checkpoints", 5) * o.get("spacing", 120.0))
            step["estimate"] = time_for(step["distance"])
        if kind in ("collect", "multi_drop"):
            step["flags"].append(f"{o.get('count', 3)} places: only the first is routed")
        elif kind in ("any_of", "all_of"):
            step["flags"].append("several objectives at once: not routed")
            lost = True
        if isinstance(o.get("to"), dict):  # "passenger", "escort": on from the place to the destination
            end = resolve(o["to"], anchors, homes, here)
            if end["mode"] == "missing":
                step["flags"].append("no such destination in this city")
            elif not end["at"]:
                lost = True
            else:
                goal = roads.snap(end["at"])
                leg = None if lost else net.path(here, goal, one_way=True) or net.path(here, goal, one_way=False)
                if leg is not None:
                    step["distance"] = round((step["distance"] or 0) + leg[0])
                    step["path"] = step["path"] + leg[1]
                    step["estimate"] = time_for(step["distance"])
                here, lost = goal, False
        if step["limit"] is not None and step["estimate"] is not None and not clocked and step["limit"] < step["estimate"]:
            step["flags"].append(f"time limit {step['limit']:.0f} s is below the {step['estimate']} s estimate")
        steps.append(step)
    return {"start": start, "steps": steps}


class Routes(Module):
    name = "route"
    title = "Route"
    tab = False  # part of the map tab

    def __init__(self, editor, city: CityRef, missions_root: Path | None = None):
        self.editor = editor  # the map module: the open city and its projection
        self.store = PackStore(city, missions_root)

    def routes(self):
        return {("POST", "/api/route"): self.run}

    def run(self, body: dict) -> dict:
        d = self.store.dirs().get(body.get("pack"))
        mission = next((m for m in self.store.missions(d) if m.get("id") == body.get("id")), None) if d else None
        if mission is None:
            return {"ok": False, "errors": [f"no mission {body.get('id')!r} in {body.get('pack')!r}"]}
        ed = self.editor
        ov = ed.ov_xz(body["overrides"]) if body.get("overrides") else overrides.load(ed.out / "overrides.json")
        errors = overrides.validate(ov)
        if errors:
            return {"ok": False, "errors": errors}
        city, _ = ed._merged(ov)
        out = route(mission, self.store.manifest(d), city)
        for s in out["steps"]:
            s["xz"] = s["at"]
            s["at"] = ed.ll(s["at"]) if s["at"] else None
            s["path"] = [ed.ll(p) for p in s["path"]]
        return {"ok": True, "start": ed.ll(out["start"]), "steps": out["steps"]}
