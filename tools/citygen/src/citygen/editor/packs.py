"""Where the editor finds mission packs (docs/missions.md): generic ones in the missions folder, a city's own
under `<city>/missions/`. Shared by the conversations and missions modules, which otherwise know nothing of each
other. A pack key is `generic:<folder>` or `city:<folder>`, only ever resolved through `dirs()`, so a request
cannot name a path."""
from __future__ import annotations

import json
import os
import re
import shutil
import zipfile
from datetime import datetime
from pathlib import Path

from citygen.editor.module import CityRef, city_path

NAME_RE = re.compile(r"^[a-z0-9_]+$")  # pack folders, conversation, mission and node ids


def read_json(path: Path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


def write_json(path: Path, data) -> None:
    """Atomic: a crash leaves the old file, never half of the new one."""
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    os.replace(tmp, path)


class PackStore:
    def __init__(self, city: CityRef | None, missions_root: Path | None = None):
        self._city = city
        self.missions_root = None if missions_root is None else Path(missions_root)

    @property
    def city_dir(self) -> Path | None:
        return city_path(self._city)

    @property
    def roots(self) -> dict[str, Path]:
        """Where packs live right now: the open city's own, and the generic ones."""
        roots = {}
        if self.city_dir is not None:
            roots["city"] = self.city_dir / "missions"
        if self.missions_root is not None:
            roots["generic"] = self.missions_root
        return roots

    def dirs(self) -> dict[str, Path]:
        found = {}
        for kind, root in self.roots.items():
            for d in sorted(root.iterdir()) if root.is_dir() else []:
                if d.is_dir() and NAME_RE.match(d.name) and (d / "pack.json").is_file():
                    found[f"{kind}:{d.name}"] = d
        return found

    def manifest(self, pack_dir: Path) -> dict:
        m = read_json(pack_dir / "pack.json")
        return m if isinstance(m, dict) else {}

    def mission_ids(self, pack_dir: Path) -> list[str]:
        """Missions of the pack: missions/*.json and the side jobs of pack.json."""
        ids = [m["id"] for f in sorted((pack_dir / "missions").glob("*.json"))
               if isinstance(m := read_json(f), dict) and m.get("id")]
        return ids + [j["id"] for j in self.manifest(pack_dir).get("side_jobs", []) if isinstance(j, dict) and j.get("id")]

    def crew_ids(self, pack_dir: Path) -> list[str]:
        return [c["id"] for c in self.manifest(pack_dir).get("crews", []) if isinstance(c, dict) and "id" in c]

    def missions(self, pack_dir: Path) -> list[dict]:
        """Every mission: missions/<id>.json (the file name is the id) then the side jobs of pack.json."""
        out = []
        for f in sorted((pack_dir / "missions").glob("*.json")) if (pack_dir / "missions").is_dir() else []:
            m = read_json(f)
            if isinstance(m, dict) and m.get("id") == f.stem:
                out.append(m)
        return out + [j for j in self.manifest(pack_dir).get("side_jobs", []) if isinstance(j, dict) and j.get("id")]

    def conversations(self, pack_dir: Path) -> dict[str, dict]:
        out = {}
        for f in sorted((pack_dir / "dialogue").glob("*.json")) if (pack_dir / "dialogue").is_dir() else []:
            c = read_json(f)
            if isinstance(c, dict) and c.get("id") == f.stem:
                out[f.stem] = c
        return out

    def trash(self, pack_dir: Path, label: str, data) -> Path:
        """Keeps a copy of something the editor is about to delete: `<pack>/.trash/<time>-<label>.json.bak`. Not *.json,
        and hidden, so neither the game's pack loader nor an export ever sees it."""
        label = re.sub(r"[^A-Za-z0-9_-]", "_", label)
        path = pack_dir / ".trash" / f"{datetime.now():%Y%m%d-%H%M%S}-{label}.json.bak"
        write_json(path, data)
        return path

    def archive_and_remove(self, pack_dir: Path) -> Path:
        return archive_and_remove(pack_dir, "pack")


def archive_and_remove(folder: Path, kind: str) -> Path:
    """Zips a whole folder (a pack, a city) into `<its parent>/.trash/<time>-<kind>-<name>.zip` (entries start with
    `<name>/`, so unzipping in the parent restores it), checks the archive, and only then deletes the folder. Hidden and
    not *.json, like every trash copy, so neither the game nor an export ever sees it."""
    if folder.is_symlink() or not folder.is_dir():
        raise ValueError(f"not a plain folder: {folder.name}")
    dest = folder.parent / ".trash" / f"{datetime.now():%Y%m%d-%H%M%S}-{kind}-{folder.name}.zip"
    dest.parent.mkdir(exist_ok=True)
    files = [f for f in sorted(folder.rglob("*")) if f.is_file() and not f.is_symlink()]
    with zipfile.ZipFile(dest, "w", zipfile.ZIP_DEFLATED) as z:
        for f in files:
            z.write(f, Path(folder.name) / f.relative_to(folder))
    with zipfile.ZipFile(dest) as z:
        if z.testzip() is not None or len(z.namelist()) != len(files):
            dest.unlink(missing_ok=True)
            raise ValueError("the backup could not be verified, so nothing was deleted")
    shutil.rmtree(folder)
    return dest


def all_choices(conv) -> list[dict]:
    """Every choice of a conversation, reachable or not."""
    nodes = conv.get("nodes", {}) if isinstance(conv, dict) else {}
    return [c for n in (nodes.values() if isinstance(nodes, dict) else []) if isinstance(n, dict)
            for c in n.get("choices", []) if isinstance(c, dict)]


def started_by(conv) -> set[str]:
    """Missions a conversation can start."""
    return {e["start_mission"] for c in all_choices(conv) if isinstance(c.get("do"), list)
            for e in c["do"] if isinstance(e, dict) and "start_mission" in e}
