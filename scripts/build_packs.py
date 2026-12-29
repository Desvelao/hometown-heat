#!/usr/bin/env python3
"""Zips every content pack under packs/ into dist/packs/<name>.zip (make packs, docs/packs.md).

Only the data the game reads goes in: .json and .md files. citygen's download cache (source/) and hand edits
(overrides.json) stay out.
"""
import json
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PACKS = ROOT / "packs"
OUT = ROOT / "dist" / "packs"


def files(pack: Path):
    for path in sorted(pack.rglob("*")):
        rel = path.relative_to(pack)
        if not path.is_file() or path.suffix not in (".json", ".md"):
            continue
        if "source" in rel.parts or ".trash" in rel.parts or path.name == "overrides.json":
            continue
        yield path, rel.as_posix()


def build(pack: Path) -> Path:
    manifest = json.loads((pack / "package.json").read_text(encoding="utf-8"))
    for key in ("format", "id", "title"):
        if not manifest.get(key):
            sys.exit(f"{pack.name}/package.json: {key} is missing")
    OUT.mkdir(parents=True, exist_ok=True)
    target = OUT / f"{pack.name}.zip"
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as out:
        for path, name in files(pack):
            out.write(path, name)
    return target


def main() -> int:
    if not PACKS.is_dir():
        print("no packs/ folder: nothing to zip")
        return 0
    for pack in sorted(p for p in PACKS.iterdir() if (p / "package.json").is_file()):
        print(f"-> {build(pack).relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
