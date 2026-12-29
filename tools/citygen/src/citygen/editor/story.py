"""The editor's story module: a read-only map of a pack's story, built from its missions and conversations.

Nodes are missions (and side jobs) plus *events*: ids a conversation marks done (`mark_done`) that are not
missions, such as a finale. An edge `a -> b` means b needs a done first: `requires.done` of a mission
("requires"), or the `if.done` of the conversation choice that starts b or marks it ("conversation").
Respect gates (`requires.respect`, `respect_at_least`) are shown on the node. Checks: cycles, missions nothing
offers, a boss or payphone that does not offer "its" mission, conditions waiting for something nothing completes,
and respect that nothing in the pack can earn. Nothing is saved: edit the parts in the other tabs.

    GET /api/story      per pack: lanes (one per crew), nodes with a grid position, edges, issues
"""
from __future__ import annotations

from collections import defaultdict
from pathlib import Path

from citygen.editor.module import CityRef, Module
from citygen.editor.packs import PackStore

EVENTS_LANE = "_events"
GENERAL_LANE = "_general"


class Story(Module):
    name = "story"
    title = "Story"

    def __init__(self, city: CityRef, missions_root: Path | None = None):
        self.store = PackStore(city, missions_root)

    def routes(self):
        return {("GET", "/api/story"): lambda _b: self.state()}

    def state(self) -> dict:
        packs = []
        for key, d in self.store.dirs().items():
            manifest = self.store.manifest(d)
            packs.append({"key": key, "title": manifest.get("title", d.name), "kind": manifest.get("kind", "generic"),
                          **analyse(manifest, self.store.missions(d), self.store.conversations(d))})
        return {"packs": packs}


def _norm(cond) -> dict:
    """A choice's `if` as {done: frozenset, respect: {crew: n}, any: n | None} (not_done and money are not story gates)."""
    cond = cond if isinstance(cond, dict) else {}
    done = cond.get("done", [])
    respect = cond.get("respect_at_least", {})
    anyr = cond.get("any_respect_at_least")
    return {"done": frozenset(done) if isinstance(done, list) else frozenset(),
            "respect": {c: n for c, n in respect.items() if isinstance(n, (int, float))} if isinstance(respect, dict) else {},
            "any": anyr if isinstance(anyr, (int, float)) else None}


def _both(a: dict, b: dict) -> dict:  # a path through two choices: everything either asks
    anys = [x for x in (a["any"], b["any"]) if x is not None]
    return {"done": a["done"] | b["done"], "any": max(anys) if anys else None,
            "respect": {c: max(a["respect"].get(c, 0), b["respect"].get(c, 0)) for c in a["respect"].keys() | b["respect"].keys()}}


def _either(a: dict, b: dict) -> dict:  # two ways into one node: only what both ask
    return {"done": a["done"] & b["done"], "any": min(a["any"], b["any"]) if a["any"] is not None and b["any"] is not None else None,
            "respect": {c: min(a["respect"][c], b["respect"][c]) for c in a["respect"].keys() & b["respect"].keys()}}


def _reachable_choices(conv) -> list[tuple[dict, dict]]:
    """[(choice, gate)] for every choice the player can reach from `start`. The gate is what the whole way there
    asks: a choice inside a node only reachable through "Answer, if the finale is due" is behind that condition too."""
    nodes = conv.get("nodes", {}) if isinstance(conv, dict) else {}
    if not isinstance(nodes, dict) or "start" not in nodes:
        return []
    entry = {"start": _norm({})}
    for _ in range(len(nodes) + 2):
        changed = False
        for nid, node in list(nodes.items()):
            if nid not in entry or not isinstance(node, dict):
                continue
            for ch in node.get("choices", []):
                nxt = ch.get("next") if isinstance(ch, dict) else None
                if nxt in nodes:
                    gate = _both(entry[nid], _norm(ch.get("if")))
                    new = gate if nxt not in entry else _either(entry[nxt], gate)
                    if new != entry.get(nxt):
                        entry[nxt] = new
                        changed = True
        if not changed:
            break
    return [(ch, _both(entry[nid], _norm(ch.get("if")))) for nid, node in nodes.items() if nid in entry and isinstance(node, dict)
            for ch in node.get("choices", []) if isinstance(ch, dict)]


def analyse(manifest: dict, missions: list[dict], conversations: dict[str, dict]) -> dict:
    crews = [c for c in manifest.get("crews", []) if isinstance(c, dict) and "id" in c]
    crew_ids = [c["id"] for c in crews]
    mis = {m["id"]: m for m in missions}
    issues: list[dict] = []

    def issue(level: str, text: str, node: str | None = None) -> None:
        issues.append({"level": level, "text": text, "node": node})

    nodes: dict[str, dict] = {}
    for m in missions:
        reward = m.get("reward", {}) if isinstance(m.get("reward"), dict) else {}
        nodes[m["id"]] = {"id": m["id"], "kind": "mission", "title": m.get("title") or m["id"], "crew": m.get("crew", ""),
                          "giver": m.get("giver", ""), "side": m.get("giver") == "phone", "repeat": bool(m.get("repeat")),
                          "money": reward.get("money", 0), "respect": reward.get("respect", {}) or {}, "gates": [], "offered_by": []}
    edges: dict[tuple[str, str, str], dict] = {}
    need = defaultdict(int)       # crew ("*" = any crew) -> the most respect something asks for
    gains = defaultdict(int)      # crew -> the respect the pack can give, once each
    unbounded: set[str] = set()   # crews a repeatable mission pays respect in

    def add_edge(a: str, b: str, kind: str, label: str = "") -> None:
        if a != b:
            edges.setdefault((a, b, kind), {"from": a, "to": b, "kind": kind, "label": label})

    for m in missions:
        req = m.get("requires", {}) if isinstance(m.get("requires"), dict) else {}
        for done in req.get("done", []):
            if done in mis:
                add_edge(done, m["id"], "requires")
        for crew, n in (req.get("respect", {}) or {}).items():
            if isinstance(n, (int, float)) and n > 0:
                need[crew] = max(need[crew], n)
                nodes[m["id"]]["gates"].append(f"{crew} ≥ {n}")
        for crew, n in (nodes[m["id"]]["respect"] or {}).items():
            if isinstance(n, (int, float)) and n > 0:
                (unbounded.add(crew) if m.get("repeat") else gains.__setitem__(crew, gains[crew] + n))

    offered: dict[str, list[str]] = defaultdict(list)
    waits: list[tuple[str, str, str]] = []  # (conversation, waits for, target)
    for cid, conv in conversations.items():
        for ch, cond in _reachable_choices(conv):
            do = [e for e in ch.get("do", []) if isinstance(e, dict)] if isinstance(ch.get("do"), list) else []
            gated = bool(cond["respect"]) or cond["any"] is not None  # cannot be what earns the respect it needs
            for e in [] if gated else do:
                for crew, n in (e.get("respect", {}) or {}).items() if isinstance(e.get("respect"), dict) else []:
                    if isinstance(n, (int, float)) and n > 0:
                        gains[crew] += n
            targets = [e["start_mission"] for e in do if "start_mission" in e] + [e["mark_done"] for e in do if "mark_done" in e]
            gate = [f"{c} ≥ {n}" for c, n in sorted(cond["respect"].items())]
            if cond["any"] is not None:
                gate.append(f"any crew ≥ {cond['any']}")
                need["*"] = max(need["*"], cond["any"])
            for c, n in cond["respect"].items():
                need[c] = max(need[c], n)
            for t in targets:
                if t not in mis and t not in nodes:
                    nodes[t] = {"id": t, "kind": "event", "title": t, "crew": "", "giver": "", "side": False, "repeat": False,
                                "money": 0, "respect": {}, "gates": [], "offered_by": [cid]}
                if t in nodes:
                    if cid not in nodes[t]["offered_by"]:
                        nodes[t]["offered_by"].append(cid)
                    nodes[t]["gates"] += [g for g in gate if g not in nodes[t]["gates"]]
                for done in sorted(cond["done"]):
                    waits.append((cid, done, t))
    for cid, done, t in waits:
        if done in nodes:
            add_edge(done, t, "conversation", cid)
        else:
            issue("error", f"{cid} waits for {done!r}, which no mission or conversation completes", t if t in nodes else None)

    for a, b, kind in list(edges):  # a conversation gate that repeats a mission's own requirement is one line
        if kind == "conversation" and (a, b, "requires") in edges:
            del edges[(a, b, kind)]

    # layers: the longest chain of requirements before a node
    preds: dict[str, set[str]] = {n: set() for n in nodes}
    for a, b, _ in edges:
        preds[b].add(a)
    layer: dict[str, int] = {}
    remaining = set(nodes)
    while remaining:
        ready = [n for n in remaining if all(p in layer for p in preds[n])]
        if not ready:
            cyc = sorted(remaining)
            issue("error", "these wait for each other, so none can start: " + ", ".join(cyc), cyc[0])
            top = max(layer.values(), default=-1) + 1
            for n in cyc:
                layer[n] = top
            break
        for n in ready:
            layer[n] = 1 + max((layer[p] for p in preds[n]), default=-1)
            remaining.discard(n)

    # lanes: one per crew, then missions of no crew, then events; slots stack nodes sharing a lane and layer
    lanes = [{"id": c["id"], "name": c.get("name", c["id"]), "color": c.get("color", "#6b6f78")} for c in crews]
    lane_of = {}
    for n, node in nodes.items():
        lane_of[n] = EVENTS_LANE if node["kind"] == "event" else node["crew"] if node["crew"] in crew_ids else GENERAL_LANE
    if GENERAL_LANE in lane_of.values():
        lanes.append({"id": GENERAL_LANE, "name": "No crew", "color": "#6b6f78"})
    if EVENTS_LANE in lane_of.values():
        lanes.append({"id": EVENTS_LANE, "name": "Events", "color": "#2b2f3a"})
    slots: dict[tuple[str, int], int] = defaultdict(int)
    for n in sorted(nodes, key=lambda x: (layer[x], x)):
        key = (lane_of[n], layer[n])
        nodes[n].update(lane=lane_of[n], layer=layer[n], slot=slots[key])
        slots[key] += 1
    for lane in lanes:
        lane["rows"] = max([count for (ln, _), count in slots.items() if ln == lane["id"]], default=1)

    # offered by someone?
    payphone = manifest.get("payphone_dialogue", "payphone")
    for m in missions:
        mid, giver = m["id"], m.get("giver")
        by = nodes[mid]["offered_by"]
        if giver in ("boss", "payphone") and not by:
            issue("warn", f"{mid}: no conversation starts it, so the player never gets it", mid)
        elif giver == "boss" and f"{m.get('crew', '')}_boss" not in by:
            issue("warn", f"{mid}: given by the boss, but {m.get('crew', '')}_boss does not offer it (only {', '.join(by)})", mid)
        elif giver == "payphone" and payphone not in by:
            issue("warn", f"{mid}: given by the payphone, but {payphone} does not offer it (only {', '.join(by)})", mid)

    # respect nothing can earn
    for crew, n in sorted(need.items()):
        if crew == "*":
            ok = bool(unbounded) or max(gains.values(), default=0) >= n
        else:
            ok = crew in unbounded or gains[crew] >= n
        if not ok:
            have = max(gains.values(), default=0) if crew == "*" else gains[crew]
            issue("warn", f"something asks for {n} respect{'' if crew == '*' else ' with ' + crew}, but the pack gives at most {have}")
    return {"lanes": lanes, "nodes": sorted(nodes.values(), key=lambda n: (n["layer"], n["lane"], n["slot"])),
            "edges": sorted(edges.values(), key=lambda e: (e["from"], e["to"], e["kind"])), "issues": issues,
            "layers": max(layer.values(), default=-1) + 1}
