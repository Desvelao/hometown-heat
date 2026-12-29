"""The editor's conversations module: reads and writes `dialogue/<id>.json` of mission packs.

Packs come from two places (docs/missions.md): generic ones in the missions folder, and the city's own under
`<city>/missions/`. The rules mirror what the game checks when it loads a pack (`MissionPack.validate`,
`Dialogue`): the vocabulary below is the contract with `core/dialogue/dialogue.gd`, change both together.

    GET /api/dialogue        packs (crews, mission ids, conversations) and the vocabulary
    PUT /api/dialogue        {pack, conversation}: validate and save dialogue/<id>.json
    POST /api/dialogue/uses  {pack, id}: what depends on a conversation: {blocking, soft}
    POST /api/dialogue/play  {conversation, state, node, choice}: one turn of a conversation, saved or not
    DELETE /api/dialogue     {pack, id}: delete it (refused while `blocking` is not empty); a copy goes to .trash
"""
from __future__ import annotations

from pathlib import Path

from citygen.editor.module import CityRef, Module
from citygen.editor.packs import NAME_RE, PackStore, read_json, started_by, write_json

MOODS = ["neutral", "happy", "smug", "serious", "angry"]
# condition / effect name -> value kind, for the page's inputs
CONDITIONS = {"done": "ids", "not_done": "ids", "respect_at_least": "crew_numbers", "any_respect_at_least": "number",
              "money_at_least": "number"}
EFFECTS = {"start_mission": "mission", "money": "number", "respect": "crew_numbers", "mark_done": "id", "end": "flag"}


class Conversations(Module):
    name = "conversations"
    title = "Conversations"

    def __init__(self, city: CityRef, missions_root: Path | None = None):
        self.store = PackStore(city, missions_root)

    def routes(self):
        return {("GET", "/api/dialogue"): lambda _b: self.state(), ("PUT", "/api/dialogue"): self.save,
                ("POST", "/api/dialogue/uses"): self.uses, ("DELETE", "/api/dialogue"): self.delete,
                ("POST", "/api/dialogue/play"): play}

    def _context(self, pack_dir: Path) -> dict:
        return {"manifest": self.store.manifest(pack_dir), "crews": self.store.crew_ids(pack_dir),
                "missions": self.store.mission_ids(pack_dir)}

    def state(self) -> dict:
        packs = []
        for key, d in self.store.dirs().items():
            ctx = self._context(d)
            convs = self.store.conversations(d)
            m = ctx["manifest"]
            required = [f"{c}_boss" for c in ctx["crews"]] + ([m["payphone_dialogue"]] if m.get("payphone_dialogue") else [])
            packs.append({"key": key, "id": m.get("id", d.name), "title": m.get("title", d.name), "kind": m.get("kind", ""),
                          "crews": m.get("crews", []), "missions": ctx["missions"], "required": required,
                          "conversations": convs})
        return {"packs": packs, "vocab": {"moods": MOODS, "conditions": CONDITIONS, "effects": EFFECTS}}

    # --- writing -------------------------------------------------------------------------------------

    def _uses(self, d: Path, cid: str) -> dict:
        blocking, soft = [], []
        manifest = self.store.manifest(d)
        for crew in self.store.crew_ids(d):
            if cid == f"{crew}_boss":
                blocking.append(f"crew {crew} needs its boss conversation")
        if cid == manifest.get("payphone_dialogue", "payphone"):
            soft.append("the payphone will not ring any more")
        talked = [m["id"] for m in self.store.missions(d)
                  if any(isinstance(o, dict) and o.get("type") == "talk" and o.get("dialogue") == cid for o in m.get("objectives", []))]
        blocking += [f"mission {m} talks through it" for m in talked]
        others = set()
        for other, conv in self.store.conversations(d).items():
            if other != cid:
                others |= started_by(conv)
        mine = started_by(self.store.conversations(d).get(cid, {}))
        soft += [f"mission {m} would no longer be offered by any conversation" for m in sorted(mine - others)]
        return {"blocking": blocking, "soft": soft}

    def uses(self, body: dict) -> dict:
        d = self.store.dirs().get(body.get("pack"))
        if d is None:
            return {"ok": False, "errors": [f"unknown pack {body.get('pack')!r}"]}
        return {"ok": True, **self._uses(d, str(body.get("id")))}

    def delete(self, body: dict) -> dict:
        d = self.store.dirs().get(body.get("pack"))
        cid = body.get("id")
        if d is None:
            return {"ok": False, "errors": [f"unknown pack {body.get('pack')!r}"]}
        conv = self.store.conversations(d).get(cid)
        if conv is None:
            return {"ok": False, "errors": [f"no conversation {cid!r} in this pack"]}
        uses = self._uses(d, cid)
        if uses["blocking"]:
            return {"ok": False, "errors": [f"cannot delete {cid}: " + "; ".join(uses["blocking"])]}
        self.store.trash(d, f"dialogue-{cid}", conv)
        (d / "dialogue" / f"{cid}.json").unlink(missing_ok=True)
        return {"ok": True}

    def save(self, body: dict) -> dict:
        dirs = self.store.dirs()
        pack = dirs.get(body.get("pack"))
        conv = body.get("conversation")
        if pack is None:
            return {"ok": False, "errors": [f"unknown pack {body.get('pack')!r}"]}
        errors, warnings = validate_conversation(conv, self._context(pack))
        if errors:
            return {"ok": False, "errors": errors, "warnings": warnings}
        write_json(pack / "dialogue" / f"{conv['id']}.json", conv)
        return {"ok": True, "warnings": warnings}


def _condition_errors(where: str, cond, ctx: dict) -> list[str]:
    if not isinstance(cond, dict):
        return [f"{where}: conditions must be an object"]
    errors = []
    for k, v in cond.items():
        kind = CONDITIONS.get(k)
        if kind is None:
            errors.append(f"{where}: unknown condition {k!r}")
        elif kind == "ids" and not (isinstance(v, list) and all(isinstance(i, str) for i in v)):
            errors.append(f"{where}: {k} must be a list of ids")
        elif kind == "number" and not isinstance(v, (int, float)):
            errors.append(f"{where}: {k} must be a number")
        elif kind == "crew_numbers":
            errors += _crew_numbers(f"{where}: {k}", v, ctx)
    return errors


def _crew_numbers(where: str, v, ctx: dict) -> list[str]:
    if not isinstance(v, dict) or not all(isinstance(n, (int, float)) for n in v.values()):
        return [f"{where} must map crews to numbers"]
    return [f"{where}: unknown crew {c!r}" for c in v if c not in ctx["crews"]]


def _effect_errors(where: str, effect, ctx: dict) -> list[str]:
    if not isinstance(effect, dict):
        return [f"{where}: an effect must be an object"]
    errors = []
    for k, v in effect.items():
        kind = EFFECTS.get(k)
        if kind is None:
            errors.append(f"{where}: unknown effect {k!r}")
        elif k == "start_mission" and v not in ctx["missions"]:
            errors.append(f"{where}: starts unknown mission {v!r}")
        elif kind == "number" and not isinstance(v, (int, float)):
            errors.append(f"{where}: {k} must be a number")
        elif kind == "id" and not (isinstance(v, str) and v):
            errors.append(f"{where}: {k} needs an id")
        elif kind == "crew_numbers":
            errors += _crew_numbers(f"{where}: {k}", v, ctx)
    return errors


# --- playing: mirrors core/dialogue/dialogue.gd, change both together ------------------------------------

START_MONEY = 500  # core/missions/progress.gd


def unmet(cond: dict, state: dict) -> list[str]:
    """Why a choice's conditions do not hold; [] when they do (Dialogue.check)."""
    done, respect = set(state["done"]), state["respect"]
    why = [f"needs {i} done" for i in cond.get("done", []) if i not in done]
    why += [f"only before {i}" for i in cond.get("not_done", []) if i in done]
    why += [f"needs {c} respect {n}" for c, n in cond.get("respect_at_least", {}).items() if respect.get(c, 0) < n]
    if "any_respect_at_least" in cond and max(respect.values(), default=-999999) < cond["any_respect_at_least"]:
        why.append(f"needs some crew's respect {cond['any_respect_at_least']}")
    if state["money"] < cond.get("money_at_least", 0):
        why.append(f"needs ${cond['money_at_least']}")
    return why


def _apply(choice: dict, state: dict) -> tuple[list[str], str, bool]:
    """The choice's effects on `state` (Dialogue.pick): (what happened, mission it starts, ends)."""
    said, mission, end = [], "", False
    for e in choice.get("do", []):
        if "money" in e:
            state["money"] = max(0, state["money"] + int(e["money"]))
            said.append(f"money {int(e['money']):+d}")
        for crew, n in (e.get("respect") or {}).items():
            state["respect"][crew] = state["respect"].get(crew, 0) + int(n)
            said.append(f"{crew} respect {int(n):+d}")
        if "mark_done" in e:
            state["done"] = sorted(set(state["done"]) | {e["mark_done"]})
            said.append(f"marks {e['mark_done']} done")
        if "start_mission" in e:
            mission = e["start_mission"]
            said.append(f"starts mission {mission}")
        end = end or bool(e.get("end"))
    return said, mission, end or not choice.get("next")


def play(body: dict) -> dict:
    """One turn: picks `choice` (an index in `node`'s list) if given, then returns the lines and choices of where
    that leaves the conversation."""
    conv = body.get("conversation")
    nodes = conv.get("nodes", {}) if isinstance(conv, dict) else {}
    node = body.get("node") or "start"
    if node not in nodes:
        return {"ok": False, "errors": [f"no node {node!r}"]}
    given = body.get("state") or {}
    state = {"done": list(given.get("done", [])), "respect": dict(given.get("respect", {})),
             "money": int(given.get("money", START_MONEY))}
    said, mission, end = [], "", False
    if body.get("choice") is not None:
        choice = nodes[node].get("choices", [])[body["choice"]]
        if unmet(choice.get("if", {}), state):
            return {"ok": False, "errors": ["that choice is not on offer"]}
        said, mission, end = _apply(choice, state)
        if not end:
            node = choice["next"]
            if node not in nodes:
                return {"ok": False, "errors": [f"no node {node!r}"]}
    out = {"ok": True, "node": node, "state": state, "effects": said, "start_mission": mission, "end": end,
           "lines": [], "choices": []}
    if not end:
        for line in nodes[node].get("lines", []):
            speaker = line.get("speaker") or conv.get("speaker", {})
            out["lines"].append({"name": speaker.get("name", ""), "portrait": speaker.get("portrait", {}),
                                 "text": line.get("text", ""), "mood": line.get("mood", "neutral")})
        out["choices"] = [{"index": i, "text": c.get("text", ""), "why": unmet(c.get("if", {}), state)}
                          for i, c in enumerate(nodes[node].get("choices", []))]
    return out


def validate_conversation(conv, ctx: dict) -> tuple[list[str], list[str]]:
    """(errors, warnings) for one conversation in a pack described by `ctx` (crews, missions)."""
    if not isinstance(conv, dict):
        return ["a conversation must be an object"], []
    errors: list[str] = []
    warnings: list[str] = []
    cid = conv.get("id")
    if not isinstance(cid, str) or not NAME_RE.match(cid):
        errors.append("id: lowercase letters, digits and _")
    speaker = conv.get("speaker")
    if not isinstance(speaker, dict) or not str(speaker.get("name", "")).strip():
        errors.append("speaker: needs a name")
    nodes = conv.get("nodes")
    if not isinstance(nodes, dict) or "start" not in nodes:
        return errors + ["no start node"], warnings
    for nid, node in nodes.items():
        if not NAME_RE.match(nid):
            errors.append(f"node {nid!r}: use lowercase letters, digits and _")
        if not isinstance(node, dict):
            errors.append(f"node {nid}: must be an object")
            continue
        lines = node.get("lines")
        if not isinstance(lines, list) or not lines:
            errors.append(f"node {nid}: needs at least one line")
        for i, line in enumerate(lines if isinstance(lines, list) else []):
            if not isinstance(line, dict) or not str(line.get("text", "")).strip():
                errors.append(f"node {nid}, line {i + 1}: empty text")
            elif line.get("mood", "neutral") not in MOODS:
                errors.append(f"node {nid}, line {i + 1}: unknown mood {line['mood']!r}")
        for i, ch in enumerate(node.get("choices", [])):
            where = f"node {nid}, choice {i + 1}"
            if not isinstance(ch, dict) or not str(ch.get("text", "")).strip():
                errors.append(f"{where}: empty text")
                continue
            if "next" in ch and ch["next"] not in nodes:
                errors.append(f"{where}: goes to missing node {ch['next']!r}")
            errors += _condition_errors(where, ch.get("if", {}), ctx)
            effects = ch.get("do", [])
            if not isinstance(effects, list):
                errors.append(f"{where}: do must be a list")
                continue
            for e in effects:
                errors += _effect_errors(where, e, ctx)
            if "next" not in ch and not any(isinstance(e, dict) and e.get("end") for e in effects):
                warnings.append(f"{where}: no next node and no end: the game ends the conversation here")
    # nodes nothing leads to
    reached, todo = set(), ["start"]
    while todo:
        n = todo.pop()
        if n in reached or not isinstance(nodes.get(n), dict):
            continue
        reached.add(n)
        todo += [c["next"] for c in nodes[n].get("choices", []) if isinstance(c, dict) and "next" in c]
    warnings += [f"node {n}: nothing leads here" for n in nodes if n not in reached]
    return errors, warnings
