#!/usr/bin/env python3
"""Keeps project.godot and export_presets.cfg in step with app.properties and the version.

app.properties is the only place the game's name and Android id are written by hand. Godot needs them in
its own files, so this script copies them there:

  project.godot       application/config/name, application/config/version, application/config/app_id
  export_presets.cfg  every Android preset: package/unique_name, version/name, version/code

The version name is APP_VERSION_NAME (environment) or the latest `## [x.y.z]` release in CHANGELOG.md.
The version code is APP_VERSION_CODE or version_code(name): (major*10000 + minor*100 + patch) * 100 + stage.

Usage: app_props.py --apply | --check | --print <name|id|url|slug|version|code>
"""
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def read_props() -> dict:
    props = {}
    for line in (ROOT / "app.properties").read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line and not line.startswith("#") and "=" in line:
            key, value = line.split("=", 1)
            props[key.strip()] = value.strip()
    for key in ("APP_NAME", "APP_ID"):
        if not props.get(key):
            sys.exit(f"app.properties: {key} is missing")
    if re.search(r'["\\]', props["APP_NAME"]):
        sys.exit("app.properties: APP_NAME must not contain double quotes or backslashes")
    return props


def version() -> tuple[str, int]:
    name = os.environ.get("APP_VERSION_NAME", "").strip()
    if not name:
        changelog = ROOT / "CHANGELOG.md"
        m = re.search(r"^## \[(\d+\.\d+\.\d+[^\]]*)\]", changelog.read_text(encoding="utf-8"), re.M) if changelog.exists() else None
        name = m.group(1) if m else "0.1.0"
    code = os.environ.get("APP_VERSION_CODE", "").strip()
    if not code:
        return name, max(1, version_code(name))
    if not code.isdigit():
        sys.exit(f"APP_VERSION_CODE must be a whole number, not {code!r}")
    return name, max(1, int(code))


# The last two digits of a version code: where a version is on its way to the release, so each upload is higher
# than the one before (1.2.3-alpha.1 < -beta.1 < -rc.1 < 1.2.3). (first offset, highest N)
STAGES = {"alpha": (0, 29), "beta": (30, 29), "rc": (60, 38)}
FINAL = 99


def version_code(name: str) -> int:
    """(major*10000 + minor*100 + patch) * 100 + the stage: 99 for a release."""
    m = re.match(r"(\d+)\.(\d+)\.(\d+)(?:-(.*))?$", name)
    if not m:
        return 1
    base = int(m.group(1)) * 10000 + int(m.group(2)) * 100 + int(m.group(3))
    suffix = m.group(4)
    if suffix is None:
        return base * 100 + FINAL
    stage = re.match(r"(alpha|beta|rc)\.(\d+)$", suffix)
    if not stage:
        return base * 100  # a development name: below any pre-release
    first, highest = STAGES[stage.group(1)]
    n = int(stage.group(2))
    if not 1 <= n <= highest:
        sys.exit(f"{name}: {stage.group(1)} numbers go from 1 to {highest}")
    return base * 100 + first + n


def slug(text: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", text.replace("'", "").lower()).strip("-")


def set_key(text: str, section: str, key: str, value: str) -> str:
    """Sets `key=value` inside `[section]`, adding the key (or the section) when missing."""
    line = f"{key}={value}"
    head = re.search(rf"^\[{re.escape(section)}\]\n", text, re.M)
    if not head:
        return text.rstrip("\n") + f"\n\n[{section}]\n\n{line}\n"
    start = head.end()
    nxt = re.search(r"^\[", text[start:], re.M)
    end = start + nxt.start() if nxt else len(text)
    body = text[start:end]
    pattern = re.compile(rf"^{re.escape(key)}=.*$", re.M)
    if pattern.search(body):
        body = pattern.sub(lambda _: line, body, count=1)
    else:
        body = line + "\n" + body
    return text[:start] + body + text[end:]


def render() -> dict[Path, str]:
    props = read_props()
    vname, vcode = version()
    out = {}

    project = ROOT / "project.godot"
    text = project.read_text(encoding="utf-8")
    text = set_key(text, "application", "config/name", f'"{props["APP_NAME"]}"')
    text = set_key(text, "application", "config/version", f'"{vname}"')
    text = set_key(text, "application", "config/app_id", f'"{props["APP_ID"]}"')
    out[project] = text

    presets = ROOT / "export_presets.cfg"
    text = presets.read_text(encoding="utf-8")
    for m in re.finditer(r'^\[(preset\.\d+)\]\n(?:(?!^\[).*\n)*?platform="Android"', text, re.M):
        section = m.group(1) + ".options"
        text = set_key(text, section, "package/unique_name", f'"{props["APP_ID"]}"')
        text = set_key(text, section, "package/name", '""')  # empty: Godot uses config/name
        text = set_key(text, section, "version/name", f'"{vname}"')
        text = set_key(text, section, "version/code", str(vcode))
    out[presets] = text
    return out


def main(argv: list[str]) -> int:
    if len(argv) == 2 and argv[0] == "--print":
        props = read_props()
        vname, vcode = version()
        values = {"name": props["APP_NAME"], "id": props["APP_ID"], "url": props.get("APP_URL", ""),
                  "slug": slug(props["APP_NAME"]), "version": vname, "code": str(vcode)}
        if argv[1] not in values:
            print(__doc__, file=sys.stderr)
            return 2
        print(values[argv[1]])
        return 0
    if argv == ["--apply"]:
        for path, text in render().items():
            if path.read_text(encoding="utf-8") != text:
                path.write_text(text, encoding="utf-8")
                print(f"updated {path.relative_to(ROOT)}")
        return 0
    if argv == ["--check"]:
        stale = [str(p.relative_to(ROOT)) for p, t in render().items() if p.read_text(encoding="utf-8") != t]
        if stale:
            print(f"out of date with app.properties/CHANGELOG.md: {', '.join(stale)} (run: make props)", file=sys.stderr)
            return 1
        print("app.properties applied")
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
