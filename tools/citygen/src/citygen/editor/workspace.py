"""The editor's workspace: which city is open. Every module that works on a city asks it for the folder on each
request (`current_dir`), so opening another city switches the whole editor at once. There may be no city open
(`make citygen-edit` without a CITY): then only the New area module is usable.

    POST /api/cities/open   {id}: open a city of the cities folder
    POST /api/cities/uses   {id}: what deleting it would take: {summary, soft}
    DELETE /api/cities      {id, confirm}: zip the city into `<cities>/.trash`, then delete it; `confirm` must be its id
    GET  /api/modules       (the shell) also lists the open city and every city
"""
from __future__ import annotations

from pathlib import Path

from citygen.editor.module import Module
from citygen.editor.packs import archive_and_remove, read_json
from citygen.package import CITY_ID_RE


class Workspace(Module):
    name = "workspace"
    tab = False
    needs_city = False

    def __init__(self, root: Path, missions_root: Path | None = None, current: str | None = None):
        self.root = Path(root)
        self.missions_root = None if missions_root is None else Path(missions_root)
        self.current = current
        self.building: set[str] = set()  # ids a New area job is writing right now (the Areas module keeps it)

    def current_dir(self) -> Path | None:
        return None if self.current is None else self.root / self.current

    def list_cities(self) -> list[dict]:
        """The packages in the cities folder: id, name, size in metres and whether the map tab can edit it (generated
        cities keep their OSM source in `source/base.json`; hand-made ones such as testtown do not)."""
        out = []
        for d in sorted(self.root.iterdir()) if self.root.is_dir() else []:
            if not d.is_dir() or not CITY_ID_RE.match(d.name) or not (d / "city.json").is_file():
                continue
            data = read_json(d / "city.json") or {}
            b = data.get("bounds") or {}
            try:
                size = [round(b["max"][0] - b["min"][0]), round(b["max"][1] - b["min"][1])]
            except (KeyError, TypeError, IndexError):
                size = None
            out.append({"id": d.name, "name": data.get("name", d.name), "size_m": size,
                        "editable": (d / "source" / "base.json").is_file()})
        return out

    def routes(self):
        return {("POST", "/api/cities/open"): self.open, ("POST", "/api/cities/uses"): self.uses,
                ("DELETE", "/api/cities"): self.delete}

    def info(self) -> dict:
        return {"city": self.current, "cities": self.list_cities()}

    def open(self, body: dict) -> dict:
        cid = body.get("id")
        if cid not in {c["id"] for c in self.list_cities()}:
            return {"ok": False, "errors": [f"no city {cid!r} in {self.root}"]}
        self.current = cid
        return {"ok": True, "city": cid}

    def _known(self, body: dict) -> tuple[Path | None, str | None]:
        cid = body.get("id")
        if cid not in {c["id"] for c in self.list_cities()}:
            return None, f"no city {cid!r} in {self.root}"
        return self.root / cid, None

    def uses(self, body: dict) -> dict:
        d, err = self._known(body)
        if err:
            return {"ok": False, "errors": [err]}
        ov = read_json(d / "overrides.json") or {}
        packs = [p.name for p in sorted((d / "missions").iterdir()) if p.is_dir() and (p / "pack.json").is_file()] if (d / "missions").is_dir() else []
        edits = {"pois": len(ov.get("pois", [])), "ramps": len(ov.get("ramps", [])), "blocks": len(ov.get("blocks", [])),
                 "features": len(ov.get("features", {})), "spawn": bool(ov.get("spawn"))}
        size = sum(f.stat().st_size for f in d.rglob("*") if f.is_file())
        summary = {"id": d.name, "name": (read_json(d / "city.json") or {}).get("name", d.name), "megabytes": round(size / 1e6, 1),
                   "edits": edits, "packs": packs}
        soft = []
        if self.current == d.name:
            soft.append("it is the city open now: the editor will have no city open")
        if len(self.list_cities()) == 1:
            soft.append("it is the last city: the game would have no map to play")
        return {"ok": True, "summary": summary, "soft": soft}

    def delete(self, body: dict) -> dict:
        d, err = self._known(body)
        if err:
            return {"ok": False, "errors": [err]}
        if body.get("confirm") != d.name:
            return {"ok": False, "errors": [f"to delete the whole city, confirm with its id ({d.name})"]}
        if d.name in self.building:
            return {"ok": False, "errors": [f"{d.name} is being built right now: wait for it to finish"]}
        try:
            backup = archive_and_remove(d, "city")
        except (OSError, ValueError) as e:
            return {"ok": False, "errors": [f"{e}"]}
        was_open = self.current == d.name
        if was_open:
            self.current = None
        return {"ok": True, "was_open": was_open, "backup": str(backup.relative_to(self.root))}
