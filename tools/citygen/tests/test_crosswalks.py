import json

from citygen import crosswalks, overrides
from citygen.cli import main


def _base(props=None):
    roads = [
        {"id": "a", "kind": "street", "width": 8.0, "points": [[-60, 0], [60, 0]]},
        {"id": "b", "kind": "street", "width": 8.0, "points": [[0, -60], [0, 60]]},
    ]
    return {"bounds": {"min": [-100, -100], "max": [100, 100]}, "roads": roads, "props": props or [], "signals": [[0, 0]]}


def test_a_crossroad_gets_one_crossing_per_arm():
    out = crosswalks.suggest(_base(), overrides.empty())
    assert len(out) == 4
    assert {tuple(p["position"]) for p in out} == {(7.0, 0.0), (-7.0, 0.0), (0.0, 7.0), (0.0, -7.0)}
    assert all(p["type"] == "crossing" and p["width"] == 8.0 for p in out)


def test_an_existing_crossing_blocks_a_duplicate():
    base = _base([{"type": "crossing", "position": [7.0, 1.0], "heading_deg": 90.0, "width": 8.0}])
    assert len(crosswalks.suggest(base, overrides.empty())) == 3


def test_it_ignores_its_own_earlier_run():
    ov = overrides.empty()
    first = crosswalks.suggest(_base(), ov)
    ov["crossings"] = {"auto": first}
    assert crosswalks.suggest(_base(), ov) == first
    assert overrides.validate(ov) == []


def test_unlit_narrow_junctions_are_skipped_and_max_works():
    base = _base()
    base["signals"] = []
    for r in base["roads"]:
        r["width"] = 5.0
    assert crosswalks.suggest(base, overrides.empty()) == []
    assert len(crosswalks.suggest(_base(), overrides.empty(), max_count=2)) == 2


def test_cli_writes_and_clears(tmp_path, built, capsys):
    out, _ = built
    root = str(out.parent)
    assert main(["--root", root, "crosswalks", out.name, "--min-width", "3"]) == 0
    assert main(["--root", root, "crosswalks", out.name, "--clear"]) == 0
    ov = json.loads((out / "overrides.json").read_text()) if (out / "overrides.json").exists() else {}
    assert "crossings" not in ov
