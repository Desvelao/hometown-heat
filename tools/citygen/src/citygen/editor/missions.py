"""The editor's missions module: missions, side jobs and the crews of a pack.

Reads and writes `missions/<id>.json` and `pack.json` (docs/missions.md). A mission whose giver is `phone` is a
side job and lives in pack.json's `side_jobs`; every other one in its own file. The vocabulary below is the
contract with `core/missions/mission_pack.gd` (givers, objectives) and `core/missions/places.gd` (place specs):
change both together.

    GET  /api/cast             who stands where: crew bosses and every "talk" objective of every pack
    GET  /api/missions         packs (manifest, missions, compatibility with this city), vocabulary, the city's anchors
    POST /api/missions/check   {pack, mission}: errors, warnings and what each place can resolve to; saves nothing
    PUT  /api/missions         {pack, mission}: validate and save
    POST /api/missions/uses    {pack, id}: what refers to a mission: {blocking, soft}
    DELETE /api/missions       {pack, id}: delete a mission (refused while `blocking` is not empty); a copy goes to .trash
    PUT  /api/pack             {pack, manifest}: validate and save the pack's title, crews, payphone...
    POST /api/pack/new         {kind: generic | city, id, title}: an empty pack
    POST /api/pack/uses        {pack}: what deleting the whole pack would take: {summary, soft}
    DELETE /api/pack           {pack, confirm}: zip the pack into .trash, then delete it; `confirm` must be its folder name
"""
from __future__ import annotations

import re
from pathlib import Path

from citygen import pipeline
from citygen.editor.module import CityRef, Module, city_path
from citygen.editor.packs import NAME_RE, PackStore, all_choices, read_json, write_json
from citygen.geo import LocalProjection
from citygen.package import ANCHOR_TYPES

GIVERS = ["payphone", "boss", "phone"]
FAIL_IF = ["car_destroyed", "busted", "wasted", "wanted", "seen_shooting", "left_car"]
CHOICES = {"what": ["cars", "people", "any"], "unit": ["metres", "seconds"], "service": ["respray", "upgrade"], "kind": ["lock", "safe"],
           "skill": ["reverse", "top_speed", "brake_stop", "handbrake_turn", "horn", "radio"],
           "targets": ["car", "thugs"]}
GROUPS = ["any_of", "all_of"]
# How mature an objective is (ContentRules, data/content.json "objective_rating"): the game offers a mission to a young
# player only when every objective is allowed. Change both together.
RATING_LEVELS = ["ok", "mild", "all"]
OBJECTIVE_RATING = {"wreck": "mild", "tail": "mild", "chase": "mild", "escape": "mild", "survive": "mild", "defend": "mild",
                    "shake": "mild", "rivals": "mild", "crack": "mild",
                    "hit": "all", "rampage": "all", "clear": "all", "ambush": "all", "rc_bomb": "all"}
NOT_IN_GROUPS = ["talk", "race", "rivals", "any_of", "all_of", "rc_race", "rc_deliver", "rc_bomb", "drone_recon"]
PICKS = ["nearest", "far", "random"]
COLOR_RE = re.compile(r"^#[0-9a-fA-F]{6}$")
# objective type -> its own fields {name: kind}; every objective also has `text` and `time` ("auto" or seconds)
OBJECTIVES = {
    "goto": {"place": "place", "radius": "number", "need_car": "bool"},
    "get_car": {"class": "vehicle", "place": "place"},
    "deliver": {"place": "place", "min_condition": "number", "explosive": "bool"},
    "race": {"checkpoints": "number", "spacing": "number", "need_car": "bool"},
    "wreck": {"class": "vehicle", "place": "place"},
    "tail": {"class": "vehicle", "place": "place", "seconds": "number", "min": "number", "max": "number"},
    "escape": {"stars": "number"},
    "clear": {"place": "place", "hostiles": "number"},
    "defend": {"class": "vehicle", "place": "place", "seconds": "number", "waves": "number", "per_wave": "number"},
    "talk": {"dialogue": "dialogue", "place": "place"},  # no place: a phone call
    "survive": {"stars": "number", "seconds": "number"},
    "collect": {"place": "place", "count": "number", "on_foot": "bool"},
    "multi_drop": {"place": "place", "count": "number", "min_condition": "number"},
    "wait": {"place": "place", "seconds": "number", "radius": "number", "on_foot": "bool"},
    "hit": {"place": "place", "name": "text", "armed": "bool", "flees": "bool"},
    "rampage": {"count": "number", "what": "choice"},
    "stunt": {"amount": "number", "unit": "choice"},
    "service": {"service": "choice"},
    "passenger": {"place": "place", "to": "place", "name": "text", "min_condition": "number"},
    "escort": {"class": "vehicle", "place": "place", "to": "place", "waves": "number", "per_wave": "number"},
    "chase": {"class": "vehicle", "place": "place"},
    "rivals": {"checkpoints": "number", "spacing": "number", "rivals": "number", "need_car": "bool"},
    "shake": {"class": "vehicle", "distance": "number", "seconds": "number"},
    "ambush": {"class": "vehicle", "place": "place", "cars": "number"},
    "rescue": {"place": "place", "to": "place", "name": "text", "min_condition": "number"},
    "tow": {"place": "place", "to": "place", "class": "vehicle"},
    "fire": {"place": "place", "count": "number", "seconds": "number"},
    "crack": {"place": "place", "kind": "choice", "difficulty": "number", "radius": "number"},
    "drill": {"skill": "choice", "amount": "number"},
    "rc_race": {"checkpoints": "number", "radius": "number"},
    "rc_deliver": {"place": "place", "item": "text", "return": "bool"},
    "rc_bomb": {"place": "place", "targets": "choice", "count": "number", "radius": "number"},
    "drone_recon": {"place": "place", "count": "number", "seconds": "number", "guards": "bool"},
    "any_of": {"objectives": "objectives"},
    "all_of": {"objectives": "objectives"},
}
# every objective may have these besides its own fields
OPTIONS = {"optional": "bool", "bonus_money": "number", "checkpoint": "bool", "traffic": "number", "hour": "number"}
COMMON = {"type", "text", "time", "time_scale", *OPTIONS}


class Missions(Module):
    name = "missions"
    title = "Missions"

    def __init__(self, city: CityRef, missions_root: Path | None = None):
        self._city = city
        self.store = PackStore(city, missions_root)
        self.vehicles_path = (Path(missions_root).parent / "data" / "vehicles.json") if missions_root is not None else None
        self.weapons_path = self.vehicles_path.with_name("weapons.json") if self.vehicles_path else None

    def routes(self):
        return {("GET", "/api/missions"): lambda _b: self.state(), ("POST", "/api/missions/check"): self.check,
                ("PUT", "/api/missions"): self.save, ("PUT", "/api/pack"): self.save_pack,
                ("POST", "/api/missions/uses"): self.uses, ("DELETE", "/api/missions"): self.delete,
                ("POST", "/api/pack/new"): self.new_pack, ("POST", "/api/pack/uses"): self.pack_uses,
                ("DELETE", "/api/pack"): self.delete_pack, ("GET", "/api/cast"): lambda _b: self.cast()}

    # --- the city (what places resolve against) ------------------------------------------------------

    @property
    def city_dir(self) -> Path | None:
        return city_path(self._city)

    def city(self) -> dict:
        """The exported package's anchors, as the game sees them, plus lat/lon for the map."""
        city_dir = self.city_dir
        if city_dir is None:  # no city open: only the generic packs, judged against nothing
            return {"id": None, "anchors": [], "has_roads": True, "bbox": None}
        data = read_json(city_dir / "city.json") or {}
        graph = read_json(city_dir / "graph.json") or {}
        out = {"id": data.get("id", city_dir.name), "anchors": [], "has_roads": bool(graph.get("edges")), "bbox": None}
        proj = None
        try:  # hand-made cities (testtown) have no OSM base: their anchors count, but cannot be drawn on a lat/lon map
            base = pipeline.load_base(city_dir)
            proj = LocalProjection(*base["source"]["origin"])
            s, w, n, e = base["source"]["bbox"]
            out["bbox"] = [[s, w], [n, e]]
        except (FileNotFoundError, ValueError, KeyError):
            pass
        for a in data.get("anchors", []):
            pos = None
            if proj is not None:
                lat, lon = proj.to_latlon(a["position"][0], a["position"][1])
                pos = [round(lat, 7), round(lon, 7)]
            out["anchors"].append({"id": a["id"], "type": a["type"], "name": a.get("name", ""), "position": pos})
        return out

    def vehicles(self) -> list[str]:
        data = read_json(self.vehicles_path) if self.vehicles_path else None
        return [v["id"] for v in data if isinstance(v, dict) and "id" in v] if isinstance(data, list) else []

    def weapons(self) -> list[str]:
        data = read_json(self.weapons_path) if self.weapons_path else None
        items = data.get("weapons", []) if isinstance(data, dict) else data
        return [w["id"] for w in items or [] if isinstance(w, dict) and "id" in w]

    # --- reading -------------------------------------------------------------------------------------

    def _load(self, pack_dir: Path) -> dict:
        manifest = self.store.manifest(pack_dir)
        missions = self.store.missions(pack_dir)
        started = set()
        for f in sorted((pack_dir / "dialogue").glob("*.json")) if (pack_dir / "dialogue").is_dir() else []:
            started |= _started_missions(read_json(f))
        return {"manifest": manifest, "missions": missions, "started": started}

    def _ctx(self, pack_dir: Path, anchors: list[dict]) -> dict:
        loaded = self._load(pack_dir)
        m = loaded["manifest"]
        return {"crews": {c["id"]: c for c in m.get("crews", []) if isinstance(c, dict) and "id" in c},
                "conversations": set(self.store.conversations(pack_dir)),
                "missions": {x["id"] for x in loaded["missions"]}, "kind": m.get("kind", "generic"),
                "started": loaded["started"], "anchors": anchors, "vehicles": self.vehicles(), "weapons": self.weapons(),
                "side_ids": {j["id"] for j in m.get("side_jobs", []) if isinstance(j, dict) and "id" in j}}

    def state(self) -> dict:
        city = self.city()
        packs = []
        for key, d in self.store.dirs().items():
            loaded = self._load(d)
            m = loaded["manifest"]
            ctx = self._ctx(d, city["anchors"])
            packs.append({"key": key, "id": m.get("id", d.name), "title": m.get("title", d.name), "kind": m.get("kind", "generic"),
                          "manifest": m, "missions": loaded["missions"],
                          "conversations": sorted(p.stem for p in (d / "dialogue").glob("*.json")) if (d / "dialogue").is_dir() else [],
                          "problems": {x["id"]: check_mission(x, ctx)["errors"] for x in loaded["missions"]},
                          "compatible": compatibility(loaded["missions"], ctx, city)})
        return {"packs": packs, "city": city,
                "vocab": {"ratings": RATING_LEVELS, "objective_rating": OBJECTIVE_RATING, "givers": GIVERS, "fail_if": FAIL_IF, "picks": PICKS, "objectives": OBJECTIVES,
                          "anchor_types": sorted(ANCHOR_TYPES), "vehicles": self.vehicles(), "weapons": self.weapons(),
                          "choices": CHOICES, "options": OPTIONS}}

    def cast(self) -> dict:
        """The characters of every pack, with the place spec that puts them on the map (the page resolves it against
        the points as they are being edited)."""
        out = []
        for key, d in self.store.dirs().items():
            manifest = self.store.manifest(d)
            if str(manifest.get("kind", "")).startswith("city:") and manifest["kind"][5:] != self.city()["id"]:
                continue
            crews = {c["id"]: c for c in manifest.get("crews", []) if isinstance(c, dict) and "id" in c}
            convs = self.store.conversations(d)
            city_id = self.city()["id"]
            default = bool(manifest.get("primary")) and manifest.get("kind") == f"city:{city_id}" or city_id in manifest.get("default_for", [])
            base = {"pack": key, "pack_title": manifest.get("title", d.name), "default": default}
            for c in crews.values():
                portrait = c.get("portrait", {})
                out.append({**base, "role": "boss", "name": c.get("boss", c["id"]), "also": [], "color": c.get("color", ""),
                            "initials": portrait.get("initials", ""), "place": {"crew_home": c["id"]}, "crew": c})
            for m in self.store.missions(d):
                for i, o in enumerate(m.get("objectives", [])):
                    if o.get("type") != "talk":
                        continue
                    conv = convs.get(o.get("dialogue"), {})
                    speaker = conv.get("speaker", {})
                    others = {line["speaker"].get("name", "") for node in conv.get("nodes", {}).values()
                              for line in node.get("lines", []) if isinstance(line.get("speaker"), dict)}
                    place = o.get("place")
                    out.append({**base, "role": "talk", "name": speaker.get("name", "?"), "also": sorted(others),
                                "color": speaker.get("portrait", {}).get("color", ""),
                                "initials": speaker.get("portrait", {}).get("initials", ""), "place": place,
                                "crew": crews.get((place or {}).get("crew_home")), "mission": m["id"],
                                "mission_title": m.get("title", m["id"]), "objective": i})
        return {"cast": out}

    # --- actions -------------------------------------------------------------------------------------

    def _pack(self, key) -> Path | None:
        return self.store.dirs().get(key)

    def check(self, body: dict) -> dict:
        d = self._pack(body.get("pack"))
        if d is None:
            return {"ok": False, "errors": [f"unknown pack {body.get('pack')!r}"]}
        res = check_mission(body.get("mission"), self._ctx(d, self.city()["anchors"]), editing=True)
        return {"ok": True, **res}

    def save(self, body: dict) -> dict:
        d = self._pack(body.get("pack"))
        if d is None:
            return {"ok": False, "errors": [f"unknown pack {body.get('pack')!r}"]}
        mission = body.get("mission")
        ctx = self._ctx(d, self.city()["anchors"])
        res = check_mission(mission, ctx, editing=True)
        if res["errors"]:
            return {"ok": False, **res}
        mid = mission["id"]
        manifest = self.store.manifest(d)
        jobs = [j for j in manifest.get("side_jobs", []) if isinstance(j, dict)]
        file = d / "missions" / f"{mid}.json"
        if mission["giver"] == "phone":  # a side job: pack.json, never a file of its own
            manifest["side_jobs"] = [mission if j.get("id") == mid else j for j in jobs]
            if mid not in ctx["side_ids"]:
                manifest["side_jobs"].append(mission)
            write_json(d / "pack.json", manifest)
            file.unlink(missing_ok=True)
        else:
            write_json(file, mission)
            if mid in ctx["side_ids"]:
                manifest["side_jobs"] = [j for j in jobs if j.get("id") != mid]
                write_json(d / "pack.json", manifest)
        return {"ok": True, "warnings": res["warnings"]}

    def _uses(self, d: Path, mid: str) -> dict:
        """`blocking`: the pack would no longer load (MissionPack.validate). `soft`: it would, but something goes stale."""
        blocking, soft = [], []
        for m in self.store.missions(d):
            req = m.get("requires", {}) if isinstance(m.get("requires"), dict) else {}
            if m["id"] != mid and mid in req.get("done", []):
                blocking.append(f"mission {m['id']} requires it")
        for cid, conv in self.store.conversations(d).items():
            if any(isinstance(e, dict) and e.get("start_mission") == mid
                   for c in all_choices(conv) if isinstance(c.get("do"), list) for e in c["do"]):
                blocking.append(f"conversation {cid} starts it")
            for c in all_choices(conv):
                cond = c.get("if", {}) if isinstance(c.get("if"), dict) else {}
                if any(mid in (cond.get(k) or []) for k in ("done", "not_done") if isinstance(cond.get(k), list)):
                    soft.append(f"conversation {cid} has a choice that checks whether it is done")
                    break
        return {"blocking": blocking, "soft": soft}

    def uses(self, body: dict) -> dict:
        d = self._pack(body.get("pack"))
        if d is None:
            return {"ok": False, "errors": [f"unknown pack {body.get('pack')!r}"]}
        return {"ok": True, **self._uses(d, str(body.get("id")))}

    def delete(self, body: dict) -> dict:
        d = self._pack(body.get("pack"))
        mid = body.get("id")
        if d is None:
            return {"ok": False, "errors": [f"unknown pack {body.get('pack')!r}"]}
        mission = next((m for m in self.store.missions(d) if m["id"] == mid), None)
        if mission is None:
            return {"ok": False, "errors": [f"no mission {mid!r} in this pack"]}
        uses = self._uses(d, mid)
        if uses["blocking"]:
            return {"ok": False, "errors": [f"cannot delete {mid}: " + "; ".join(uses["blocking"])]}
        self.store.trash(d, f"mission-{mid}", mission)
        manifest = self.store.manifest(d)
        if any(isinstance(j, dict) and j.get("id") == mid for j in manifest.get("side_jobs", [])):
            manifest["side_jobs"] = [j for j in manifest["side_jobs"] if not (isinstance(j, dict) and j.get("id") == mid)]
            write_json(d / "pack.json", manifest)
        if NAME_RE.match(str(mid)):
            (d / "missions" / f"{mid}.json").unlink(missing_ok=True)
        return {"ok": True}

    def save_pack(self, body: dict) -> dict:
        d = self._pack(body.get("pack"))
        incoming = body.get("manifest")
        if d is None or not isinstance(incoming, dict):
            return {"ok": False, "errors": ["unknown pack or no manifest"]}
        errors = validate_manifest(incoming)
        if errors:
            return {"ok": False, "errors": errors}
        manifest = self.store.manifest(d)
        for k in ("title", "description", "primary", "crews", "payphone_dialogue"):  # the rest (id, kind, side_jobs) stays
            if k in incoming and incoming[k] not in ("", None):
                manifest[k] = incoming[k]
            else:
                manifest.pop(k, None)
        manifest.setdefault("crews", [])
        write_json(d / "pack.json", manifest)
        return {"ok": True}

    def pack_uses(self, body: dict) -> dict:
        d = self._pack(body.get("pack"))
        if d is None:
            return {"ok": False, "errors": [f"unknown pack {body.get('pack')!r}"]}
        m = self.store.manifest(d)
        langs = sorted(f.stem for f in (d / "lang").glob("*.json")) if (d / "lang").is_dir() else []
        summary = {"folder": d.name, "missions": len(self.store.missions(d)), "conversations": len(self.store.conversations(d)),
                   "languages": langs}
        soft = []
        generic = [k for k in self.store.dirs() if k.startswith("generic:")]
        if body["pack"].startswith("generic:") and len(generic) == 1:
            soft.append("it is the last generic pack: a map without a pack of its own would have no missions")
        if m.get("primary") and str(m.get("kind", "")).startswith("city:"):
            soft.append("it is this map's default story: the map falls back to a generic pack")
        return {"ok": True, "summary": summary, "soft": soft}

    def delete_pack(self, body: dict) -> dict:
        d = self._pack(body.get("pack"))
        if d is None:
            return {"ok": False, "errors": [f"unknown pack {body.get('pack')!r}"]}
        if body.get("confirm") != d.name:
            return {"ok": False, "errors": [f"to delete the whole pack, confirm with its folder name ({d.name})"]}
        try:
            backup = self.store.archive_and_remove(d)
        except (OSError, ValueError) as e:
            return {"ok": False, "errors": [f"{e}"]}
        return {"ok": True, "backup": str(backup.relative_to(backup.parent.parent))}

    def new_pack(self, body: dict) -> dict:
        kind, pid, title = body.get("kind"), body.get("id"), str(body.get("title") or "").strip()
        if kind not in ("generic", "city") or kind not in self.store.roots:
            return {"ok": False, "errors": ["kind must be generic or city"]}
        if not isinstance(pid, str) or not NAME_RE.match(pid):
            return {"ok": False, "errors": ["id: lowercase letters, digits and _"]}
        d = self.store.roots[kind] / pid
        if d.exists():
            return {"ok": False, "errors": [f"pack {pid} already exists"]}
        city_id = self.city()["id"]
        write_json(d / "pack.json", {"id": pid, "title": title or pid, "kind": "generic" if kind == "generic" else f"city:{city_id}",
                                     "crews": []})
        return {"ok": True, "key": f"{kind}:{pid}"}


# --- rules ---------------------------------------------------------------------------------------------


def _started_missions(conv) -> set[str]:
    out = set()
    nodes = conv.get("nodes", {}) if isinstance(conv, dict) else {}
    for node in nodes.values() if isinstance(nodes, dict) else []:
        for ch in node.get("choices", []) if isinstance(node, dict) else []:
            for e in ch.get("do", []) if isinstance(ch, dict) else []:
                if isinstance(e, dict) and "start_mission" in e:
                    out.add(e["start_mission"])
    return out


def validate_manifest(m: dict) -> list[str]:
    errors = []
    if not str(m.get("title", "")).strip():
        errors.append("title: needed")
    if m.get("payphone_dialogue") and not NAME_RE.match(str(m["payphone_dialogue"])):
        errors.append("payphone_dialogue: a conversation id")
    seen = set()
    for i, c in enumerate(m.get("crews", [])):
        where = f"crew {i + 1}"
        if not isinstance(c, dict) or not NAME_RE.match(str(c.get("id", ""))):
            errors.append(f"{where}: id of lowercase letters, digits and _")
            continue
        where = f"crew {c['id']}"
        if not isinstance(c.get("anchor", ""), str):
            errors.append(f"{where}: anchor is a point of interest's id")
        if c["id"] in seen:
            errors.append(f"{where}: used twice")
        seen.add(c["id"])
        if not str(c.get("name", "")).strip() or not str(c.get("boss", "")).strip():
            errors.append(f"{where}: needs a name and a boss")
        if not COLOR_RE.match(str(c.get("color", ""))):
            errors.append(f"{where}: color like #ff2d55")
        home = c.get("home", [])
        if not isinstance(home, list) or any(not isinstance(t, str) or not re.match(r"^[a-z][a-z0-9_]*$", t) for t in home):
            errors.append(f"{where}: home is a list of place types")
    return errors


def _place_errors(where: str, spec, ctx: dict) -> list[str]:
    if not isinstance(spec, dict):
        return [f"{where}: place must be an object"]
    errors = []
    modes = [k for k in ("anchor", "crew_home", "road", "type") if k in spec]
    if modes == ["anchor", "type"]:  # that anchor where the city has it, else by type
        if not isinstance(spec["anchor"], str) or not spec["anchor"]:
            errors.append(f"{where}: anchor needs an id")
        return errors + _place_errors(where, {k: v for k, v in spec.items() if k != "anchor"}, ctx)
    if modes == ["anchor", "road"]:  # that anchor where the city has it, else a road point
        if not isinstance(spec["anchor"], str) or not spec["anchor"]:
            errors.append(f"{where}: anchor needs an id")
        return errors + _place_errors(where, {"road": spec["road"]}, ctx)
    if len(modes) != 1:
        return [f"{where}: a place has exactly one of anchor, crew_home, road or type"]
    mode = modes[0]
    if mode == "anchor":
        if not ctx["kind"].startswith("city:"):
            errors.append(f"{where}: an anchor needs a type fallback outside map-specific packs")
        if not isinstance(spec["anchor"], str) or not spec["anchor"]:
            errors.append(f"{where}: anchor needs an id")
    elif mode == "crew_home" and spec["crew_home"] not in ctx["crews"]:
        errors.append(f"{where}: crew_home of unknown crew {spec['crew_home']!r}")
    elif mode == "road":
        r = spec["road"]
        if not isinstance(r, dict) or not all(isinstance(r.get(k, 0), (int, float)) for k in ("min", "max")) \
                or r.get("min", 100) > r.get("max", 400):
            errors.append(f"{where}: road needs min and max, min no larger than max")
    elif mode == "type":
        for key in ("type", "fallback"):
            v = spec.get(key, [])
            if not isinstance(v, list) or any(not isinstance(t, str) or not re.match(r"^[a-z][a-z0-9_]*$", t) for t in v):
                errors.append(f"{where}: {key} is a list of place types")
        if not spec["type"]:
            errors.append(f"{where}: type needs at least one place type")
        if spec.get("pick", "nearest") not in PICKS:
            errors.append(f"{where}: pick is one of {PICKS}")
    return errors


def place_candidates(spec, ctx: dict) -> dict:
    """What a place can resolve to in this city: {anchors: [ids], note, ok}. Mirrors Places.resolve / needs."""
    anchors = ctx["anchors"]
    if not isinstance(spec, dict):
        return {"anchors": [], "note": "", "ok": True}
    if "anchor" in spec and "type" in spec:
        if any(a["id"] == spec["anchor"] for a in anchors):
            return {"anchors": [spec["anchor"]], "ok": True, "note": ""}
        other = place_candidates({k: v for k, v in spec.items() if k != "anchor"}, ctx)
        return {**other, "note": f"no anchor {spec['anchor']!r} here, by type instead. {other['note']}".strip()}
    if "anchor" in spec and "road" in spec:
        if any(a["id"] == spec["anchor"] for a in anchors):
            return {"anchors": [spec["anchor"]], "ok": True, "note": ""}
        return {"anchors": [], "ok": True, "note": f"no anchor {spec['anchor']!r} here: a road point near the player"}
    if "anchor" in spec:
        found = [a["id"] for a in anchors if a["id"] == spec["anchor"]]
        return {"anchors": found, "ok": bool(found), "note": "" if found else f"this city has no anchor {spec['anchor']!r}"}
    if "crew_home" in spec:
        crew = ctx["crews"].get(spec["crew_home"], {})
        types = crew.get("home", [])
        own = [a["id"] for a in anchors if a["id"] == crew.get("anchor")]
        if own:
            return {"anchors": own, "ok": True, "note": "the crew's home"}
        found = [a["id"] for a in anchors if a["type"] in types]
        return {"anchors": found, "ok": True, "note": f"the crew's home: its first {'/'.join(types) or 'place'} here, else a road point"}
    if "road" in spec:
        return {"anchors": [], "ok": True, "note": "a road point at that distance from the player"}
    types = list(spec.get("type", [])) + list(spec.get("fallback", []))
    if "road" in types:
        found = [a["id"] for a in anchors if a["type"] in types]
        return {"anchors": found, "ok": True, "note": "falls back to a road point when none of these exist"}
    found = [a["id"] for a in anchors if a["type"] in types]
    return {"anchors": found, "ok": bool(found),
            "note": "" if found else f"this city has no {' or '.join(types)}: the pack would not fit here"}


def _positive(v) -> bool:
    return isinstance(v, (int, float)) and not isinstance(v, bool) and v > 0


def all_objectives(m: dict) -> list[dict]:
    """Every objective, the ones inside groups included."""
    out = []
    for o in m.get("objectives", []) if isinstance(m.get("objectives"), list) else []:
        if isinstance(o, dict):
            out.append(o)
            out += all_objectives(o)
    return out


def _check_objective(where: str, o, ctx: dict, errors: list[str], warnings: list[str], child: bool = False) -> dict | None:
    """Adds what is wrong with one objective; returns what its `place` can resolve to."""
    if not isinstance(o, dict) or o.get("type") not in OBJECTIVES:
        errors.append(f"{where}: unknown objective type {o.get('type') if isinstance(o, dict) else o!r}")
        return None
    fields = OBJECTIVES[o["type"]]
    found = None
    if not child and not str(o.get("text", "")).strip():
        errors.append(f"{where}: needs text, the line the player reads")
    t = o.get("time")
    if t is not None and t != "auto" and not _positive(t):
        errors.append(f"{where}: time is \"auto\" or seconds")
    for k, kind in {**fields, **OPTIONS}.items():
        v = o.get(k)
        if k == "dialogue":
            if v not in ctx["conversations"]:
                errors.append(f"{where}: needs a conversation of this pack, not {v!r}")
        elif kind == "place":
            if v is None and o["type"] == "talk":
                pass
            elif v is None:
                errors.append(f"{where}: needs a {'place' if k == 'place' else 'destination (to)'}")
            else:
                label = where if k == "place" else f"{where} (to)"
                bad = _place_errors(label, v, ctx)
                errors += bad
                if not bad:
                    res = place_candidates(v, ctx)
                    if k == "place":
                        found = res
                    if not res["ok"]:
                        warnings.append(f"{label}: {res['note']}")
        elif kind == "objectives":
            if not isinstance(v, list) or not v:
                errors.append(f"{where}: needs objectives")
                continue
            for i, c in enumerate(v):
                inner = f"{where}.{i + 1}"
                if isinstance(c, dict) and c.get("type") in NOT_IN_GROUPS:
                    errors.append(f"{inner}: {c['type']} cannot be inside {o['type']}")
                else:
                    _check_objective(inner, c, ctx, errors, warnings, child=True)
        elif v is None:
            continue
        elif kind == "number" and (isinstance(v, bool) or not isinstance(v, (int, float)) or v < 0):
            errors.append(f"{where}: {k} must be a number, zero or more")
        elif kind == "bool" and not isinstance(v, bool):
            errors.append(f"{where}: {k} is on or off")
        elif kind == "text" and not isinstance(v, str):
            errors.append(f"{where}: {k} is text")
        elif kind == "choice" and v not in CHOICES[k]:
            errors.append(f"{where}: {k} is one of {CHOICES[k]}")
        elif kind == "vehicle" and (not isinstance(v, str) or (ctx["vehicles"] and v not in ctx["vehicles"])):
            errors.append(f"{where}: unknown vehicle class {v!r}")
    if o["type"] in ("deliver", "multi_drop", "passenger") and isinstance(o.get("min_condition"), (int, float)) and o["min_condition"] > 1:
        errors.append(f"{where}: min_condition is 0 to 1")
    if o.get("optional") and (t is None or o["type"] in ("defend", "survive")):
        errors.append(f"{where}: an optional objective needs a time it can run out of")
    for k in o:
        if k not in COMMON and k not in fields:
            warnings.append(f"{where}: {k!r} is not used by {o['type']}")
    return found


def objective_rating(o: dict) -> str:
    """The maturity of one objective: its own, and the worst of the objectives inside a group (ContentRules.objective_level)."""
    level = OBJECTIVE_RATING.get(o.get("type"), "ok")
    if o.get("type") == "deliver" and o.get("explosive"):
        level = "all"
    for child in o.get("objectives", []) or []:
        if isinstance(child, dict) and RATING_LEVELS.index(objective_rating(child)) > RATING_LEVELS.index(level):
            level = objective_rating(child)
    return level


def mission_rating(m: dict) -> str:
    """Who the mission suits: "ok" (everyone), "mild" (10 and up) or "all" (teens and up), the worst of its objectives
    and its own optional `rating`."""
    worst = m.get("rating", "ok") if m.get("rating") in RATING_LEVELS else "ok"
    for o in m.get("objectives", []) or []:
        if isinstance(o, dict) and RATING_LEVELS.index(objective_rating(o)) > RATING_LEVELS.index(worst):
            worst = objective_rating(o)
    return worst


def check_mission(m, ctx: dict, editing: bool = False) -> dict:
    """{errors, warnings, places}: `places` has one entry per objective with `place`. With `editing`, the
    mission is judged as new or changed (its id may already exist)."""
    errors: list[str] = []
    warnings: list[str] = []
    places: list[dict | None] = []
    if not isinstance(m, dict):
        return {"errors": ["a mission must be an object"], "warnings": [], "places": []}
    mid = m.get("id")
    if not isinstance(mid, str) or not NAME_RE.match(mid):
        errors.append("id: lowercase letters, digits and _")
    if not str(m.get("title", "")).strip():
        errors.append("title: needed")
    giver = m.get("giver")
    if giver not in GIVERS:
        errors.append(f"giver: one of {GIVERS}")
    crew = m.get("crew", "")
    if crew and crew not in ctx["crews"]:
        errors.append(f"crew: unknown crew {crew!r}")
    if giver == "boss" and not crew:
        errors.append("giver boss needs a crew: it is that crew's boss who offers it")
    req = m.get("requires", {})
    if not isinstance(req, dict):
        errors.append("requires: must be an object")
        req = {}
    for need in req.get("done", []):
        if need == mid:
            errors.append("requires: a mission cannot require itself")
        elif need not in ctx["missions"]:
            errors.append(f"requires: unknown mission {need!r}")
    for c, n in (req.get("respect", {}) or {}).items():
        if c not in ctx["crews"]:
            errors.append(f"requires: respect of unknown crew {c!r}")
        elif not isinstance(n, (int, float)):
            errors.append(f"requires: respect of {c} must be a number")
    if "rating" in m and m["rating"] not in RATING_LEVELS:
        errors.append(f"rating: one of {RATING_LEVELS}")
    objectives = m.get("objectives")
    if not isinstance(objectives, list) or not objectives:
        errors.append("no objectives")
        objectives = []
    for i, o in enumerate(objectives):
        places.append(_check_objective(f"objective {i + 1}", o, ctx, errors, warnings))
    for f in m.get("fail_if", []):
        if f not in FAIL_IF:
            errors.append(f"fail_if: unknown {f!r}")
        elif f == "wanted" and any(o.get("type") in ("escape", "survive") for o in all_objectives(m)):
            errors.append("fail_if: wanted cannot go with escape or survive")
    if "time_limit" in m and not _positive(m["time_limit"]):
        errors.append("time_limit: seconds")
    bonus = m.get("bonus", {})
    if not isinstance(bonus, dict) or not all(isinstance(bonus.get(k, 0), (int, float)) for k in ("money", "time", "min_condition")):
        errors.append("bonus: money, time and min_condition are numbers")
    else:
        for c in bonus.get("respect", {}) or {}:
            if c not in ctx["crews"]:
                errors.append(f"bonus: respect of unknown crew {c!r}")
    reward = m.get("reward", {})
    if not isinstance(reward, dict) or not isinstance(reward.get("money", 0), (int, float)):
        errors.append("reward: money must be a number")
    else:
        for k, known in (("weapon", ctx.get("weapons")), ("vehicle", ctx.get("vehicles"))):
            if k in reward and known and reward[k] not in known:
                errors.append(f"reward: unknown {k} {reward[k]!r}")
        for c, n in (reward.get("respect", {}) or {}).items():
            if c not in ctx["crews"]:
                errors.append(f"reward: respect of unknown crew {c!r}")
            elif not isinstance(n, (int, float)):
                errors.append(f"reward: respect of {c} must be a number")
    if editing and isinstance(mid, str) and giver in ("payphone", "boss") and mid not in ctx["started"]:
        warnings.append("no conversation starts this mission yet: add a choice with start_mission in a conversation")
    if editing and isinstance(mid, str) and giver in ("payphone", "boss") and mid in ctx["side_ids"]:
        warnings.append("this id is also a side job: the file would shadow it")
    return {"errors": errors, "warnings": warnings, "places": places,
            "rating": mission_rating(m)}


def compatibility(missions: list[dict], ctx: dict, city: dict) -> list[str]:
    """[] when the pack can be played on this city, else why not (MissionPack.compatible_with)."""
    reasons = []
    kind = ctx["kind"]
    if kind.startswith("city:") and kind[5:] != city["id"]:
        reasons.append(f"made for {kind[5:]}")
    if not city["has_roads"]:
        reasons.append("the map has no road network")
    for m in missions:
        for o in all_objectives(m):
            for key in ("place", "to"):
                spec = o.get(key)
                if isinstance(spec, dict) and not place_candidates(spec, ctx)["ok"]:
                    reasons.append(f"{m.get('id')}: {place_candidates(spec, ctx)['note']}")
    return reasons
