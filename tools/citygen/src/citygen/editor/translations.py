"""The editor's translations module: `lang/<lang>.json` of a pack, as a table of English text against its translation.

The game (`MissionPack.translate`) replaces, wherever it finds them, every `text`, `title`, `description` and
`name` string that has an entry in the table of the player's language; a string without an entry stays English.
So the table is flat: English -> translation. This module lists the strings of a pack, in the order the player meets
them, and edits the table. Names (`name` only: crews, speakers) may stay as they are, the rest should be translated.
`%s`, `%d` and `{action}` markers must be the same in both languages (tests/unit/test_localization.gd checks it).
Change this together with `MissionPack.TEXT_FIELDS`.

    GET  /api/lang        packs: their strings and one table per language
    PUT  /api/lang        {pack, lang, table}: validate and save lang/<lang>.json (empty translations are dropped)
    POST /api/lang/new    {pack, lang}: an empty table for a new language
"""
from __future__ import annotations

import re
from pathlib import Path

from citygen.editor.module import CityRef, Module
from citygen.editor.packs import PackStore, read_json, write_json

TEXT_FIELDS = ("text", "title", "description", "name")
LANG_RE = re.compile(r"^[a-z]{2,3}$")
MARKER_RE = re.compile(r"%[sd]|\{[a-z_]+\}")
CONTEXTS = {"lines": "line", "choices": "choice", "objectives": "objective"}


class Translations(Module):
    name = "translations"
    title = "Translations"

    def __init__(self, city: CityRef, missions_root: Path | None = None):
        self.store = PackStore(city, missions_root)

    def routes(self):
        return {("GET", "/api/lang"): lambda _b: self.state(), ("PUT", "/api/lang"): self.save,
                ("POST", "/api/lang/new"): self.new_language}

    def state(self) -> dict:
        packs = []
        for key, d in self.store.dirs().items():
            m = self.store.manifest(d)
            tables = {f.stem: t for f in sorted((d / "lang").glob("*.json")) if LANG_RE.match(f.stem)
                      and isinstance(t := read_json(f), dict)} if (d / "lang").is_dir() else {}
            packs.append({"key": key, "title": m.get("title", d.name), "kind": m.get("kind", "generic"),
                          "strings": pack_strings(self.store, d), "tables": tables})
        return {"packs": packs}

    def _lang_file(self, body: dict) -> tuple[Path | None, str | None]:
        d = self.store.dirs().get(body.get("pack"))
        lang = body.get("lang")
        if d is None:
            return None, f"unknown pack {body.get('pack')!r}"
        if not isinstance(lang, str) or not LANG_RE.match(lang) or lang == "en":
            return None, "lang: a language code such as es (English is the source text)"
        return d / "lang" / f"{lang}.json", None

    def save(self, body: dict) -> dict:
        path, err = self._lang_file(body)
        if err:
            return {"ok": False, "errors": [err]}
        table = body.get("table")
        errors = validate_table(table)
        if errors:
            return {"ok": False, "errors": errors}
        pack_dir = path.parent.parent
        order = {s["text"]: i for i, s in enumerate(pack_strings(self.store, pack_dir))}
        # the pack's own order first (easy to diff), anything else (texts since edited) after it, as received
        keep = {k: v for k, v in table.items() if v.strip()}
        known = sorted((k for k in keep if k in order), key=order.get)
        write_json(path, {k: keep[k] for k in known + [k for k in keep if k not in order]})
        return {"ok": True, "saved": len(keep)}

    def new_language(self, body: dict) -> dict:
        path, err = self._lang_file(body)
        if err:
            return {"ok": False, "errors": [err]}
        if path.exists():
            return {"ok": False, "errors": [f"{body['lang']} already exists in this pack"]}
        write_json(path, {})
        return {"ok": True}


def validate_table(table) -> list[str]:
    if not isinstance(table, dict):
        return ["the table must map English text to its translation"]
    errors = []
    for k, v in table.items():
        if not isinstance(v, str):
            errors.append(f"{k!r}: the translation must be text")
        elif v.strip() and sorted(MARKER_RE.findall(v)) != sorted(MARKER_RE.findall(k)):
            errors.append(f"{k!r}: keep the same {', '.join(sorted(set(MARKER_RE.findall(k)))) or 'markers (none here)'} as the English")
    return errors


def _walk(item, found: dict, where: str, path: tuple[str, ...] = ()) -> None:
    """Every translatable string under `item`, like MissionPack.translate, with what it is and where it came from."""
    if isinstance(item, dict):
        for k, v in item.items():
            if isinstance(v, str) and k in TEXT_FIELDS and v.strip():
                kind = next((CONTEXTS[p] for p in reversed(path) if p in CONTEXTS), k) if k == "text" else k
                entry = found.setdefault(v, {"text": v, "kinds": [], "where": [], "names_only": True})
                if kind not in entry["kinds"]:
                    entry["kinds"].append(kind)
                if where not in entry["where"]:
                    entry["where"].append(where)
                entry["names_only"] = entry["names_only"] and k == "name"
            elif isinstance(v, (dict, list)):
                _walk(v, found, where, path + (k,))
    elif isinstance(item, list):
        for v in item:
            _walk(v, found, where, path)


def pack_strings(store: PackStore, pack_dir: Path) -> list[dict]:
    """The pack's strings in reading order: pack.json, missions, then conversations. `optional`: only ever a name."""
    found: dict[str, dict] = {}
    _walk(store.manifest(pack_dir), found, "pack")
    for m in store.missions(pack_dir):
        _walk(m, found, m["id"])
    for cid, conv in store.conversations(pack_dir).items():
        _walk(conv, found, cid)
    return [{"text": e["text"], "kinds": e["kinds"], "where": e["where"][:4], "more": max(0, len(e["where"]) - 4),
             "optional": e["names_only"]} for e in found.values()]
