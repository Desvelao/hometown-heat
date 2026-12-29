"""Prop edits in overrides.json, the characters list, and the anchor-or-road place."""
import json
from pathlib import Path

from citygen import overrides
from citygen.editor.missions import Missions, check_mission
from citygen.steps import props

ROOT = Path(__file__).resolve().parents[3]


def _city():
    return {"props": [{"type": "tree", "position": [1.0, 2.0], "size": 1.0}, {"type": "lamp", "position": [3.0, 4.0], "heading_deg": 0}]}


def test_add_move_delete_and_stale():
    city = _city()
    ov = {"props": [{"id": "pr1", "type": "tree", "position": [9, 9], "size": 2}],
          "prop_edits": {"tree@1.00,2.00": {"position": [5, 6]}, "lamp@3.00,4.00": {"delete": True}, "lamp@0.00,0.00": {"delete": True}}}
    warnings = props.apply_edits(city, ov)
    assert [(p["id"], p["position"]) for p in city["props"]] == [("tree@1.00,2.00", [5, 6]), ("pr1", [9, 9])]
    assert warnings == ["prop edit lamp@0.00,0.00: no such prop any more"]


def test_validation():
    ok = {"props": [{"id": "pr1", "type": "awning", "position": [0, 0], "label": "BAR", "color": "#ff2d55", "width": 3}]}
    assert overrides.validate(ok) == []
    bad = {"props": [{"id": "pr1", "type": "statue", "position": [0]}, {"id": "pr2", "type": "awning", "position": [0, 0], "label": "Joe's"}],
           "prop_edits": {"tree@1,2": {"size": 0}}}
    text = " | ".join(overrides.validate(bad))
    for fragment in ("unknown type", "position", "category words", "above 0"):
        assert fragment in text
    assert overrides.next_id(ok, "pr") == "pr2"


def test_export_writes_edits_and_no_ids(built):
    out, _ = built
    from citygen import pipeline

    def exported():
        return [p for f in sorted((out / "chunks").glob("*.json")) for p in json.loads(f.read_text())["props"]]

    pipeline.export(out)
    before = exported()
    victim = next(p for p in before if p["type"] == "lamp")
    ov = overrides.load(out / "overrides.json")
    ov["prop_edits"] = {props.prop_key(victim): {"delete": True}}
    ov["props"] = [{"id": "pr1", "type": "tree", "position": [victim["position"][0], victim["position"][1]], "size": 1.0}]
    overrides.save(out / "overrides.json", ov)
    pipeline.export(out)
    after = exported()
    assert len(after) == len(before) and victim not in after
    assert not any("id" in p for p in after)


def test_anchor_or_road():
    ctx = {"crews": {}, "missions": set(), "kind": "generic", "started": set(), "anchors": [], "vehicles": [], "side_ids": set(),
           "conversations": {"c"}}
    m = {"id": "m", "title": "M", "giver": "phone", "objectives": [
        {"type": "talk", "dialogue": "c", "text": "T", "place": {"anchor": "spot", "road": {"min": 30, "max": 80}}}]}
    res = check_mission(m, ctx)
    assert res["errors"] == [] and res["places"][0]["ok"]
