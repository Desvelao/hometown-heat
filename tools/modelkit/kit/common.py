"""Paths and model.json, shared by the Blender scripts and the plain Python ones (no bpy here)."""

import json
import os
import re
from pathlib import Path

KIT = Path(__file__).resolve().parent.parent
PROJECT = Path(os.environ.get("PROJECT_DIR", KIT))
REVIEW = PROJECT / os.environ.get("REVIEW_DIR", "build/models")
NAME_RE = re.compile(r"^[a-z][a-z0-9_]*$")


def check_name(name: str) -> str:
    if not NAME_RE.match(name):
        raise SystemExit(f"bad model name {name!r}: lowercase letters, digits and _")
    return name


def model_dir(name: str) -> Path:
    path = KIT / "models" / check_name(name)
    if not (path / "model.json").is_file():
        raise SystemExit(f"no model {name!r} (models/{name}/model.json)")
    return path


def load_json(path: Path) -> dict:
    return json.loads(path.read_text()) if path.is_file() else {}


def load_model(name: str) -> dict:
    model = load_json(model_dir(name) / "model.json")
    model.setdefault("forward", "-Z")
    model.setdefault("budgets", {})
    model.setdefault("review", {})
    model.setdefault("slots", [])
    return model


def output_path(name: str, model: dict) -> Path:
    if "output" in model:
        return PROJECT / model["output"]
    return REVIEW / name / f"{name}.glb"
