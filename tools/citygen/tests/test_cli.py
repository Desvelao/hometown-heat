import json

import pytest

from citygen.cli import main


def test_build_needs_an_area_and_id():
    with pytest.raises(SystemExit):
        main(["build", "--id", "x"])
    with pytest.raises(SystemExit):
        main(["build", "--bbox", "41.39,2.15,41.40,2.16"])


def test_build_rejects_bad_input():
    with pytest.raises(SystemExit):
        main(["build", "--bbox", "41.4,2.1,41.3,2.2", "--id", "x"])
    with pytest.raises(SystemExit):
        main(["build", "--bbox", "41.39,2.15,41.40,2.16", "--id", "Bad Id"])


def test_build_with_osm_file(tmp_path, osm_file, capsys):
    root = ["--root", str(tmp_path)]
    assert main(root + ["build", "--bbox", "41.3990,2.1500,41.4010,2.1530", "--id", "mini", "--osm-file", str(osm_file)]) == 0
    assert "4 buildings" in capsys.readouterr().out
    assert main(["validate", str(tmp_path / "mini")]) == 0


def test_export_without_build(tmp_path, capsys):
    assert main(["--root", str(tmp_path), "export", "nothing"]) == 1
    assert "citygen build" in capsys.readouterr().err


def test_testtown_then_validate(tmp_path):
    out = tmp_path / "town"
    assert main(["testtown", "--out", str(out)]) == 0
    assert main(["validate", str(out)]) == 0
    city = json.loads((out / "city.json").read_text())
    assert city["format"] == 1 and city["chunks"][0]["file"] == "chunks/0_0.json"


def test_validate_checks_city_mission_packs(tmp_path, capsys):
    out = tmp_path / "town"
    assert main(["testtown", "--out", str(out)]) == 0
    pack = out / "missions" / "mine"
    (pack / "missions").mkdir(parents=True)
    (pack / "pack.json").write_text('{"id": "mine", "kind": "city:testtown"}')
    (pack / "missions" / "a.json").write_text('{"id": "a"}')
    assert main(["validate", str(out)]) == 0
    (pack / "missions" / "b.json").write_text('{"no_id": true}')
    assert main(["validate", str(out)]) == 1
    assert "b.json: needs an id" in capsys.readouterr().err


def test_signals_command(tmp_path, osm_file, capsys):
    root = ["--root", str(tmp_path)]
    assert main(root + ["build", "--bbox", "41.3990,2.1500,41.4010,2.1530", "--id", "mini", "--osm-file", str(osm_file)]) == 0
    capsys.readouterr()
    assert main(root + ["signals", "mini", "--dry-run", "--min-width", "3", "--spacing", "20"]) == 0
    assert "traffic lights" in capsys.readouterr().out
    assert not (tmp_path / "mini" / "overrides.json").exists(), "a dry run saves nothing"
    assert main(root + ["signals", "mini", "--min-width", "3", "--spacing", "20"]) == 0
    saved = json.loads((tmp_path / "mini" / "overrides.json").read_text()) if (tmp_path / "mini" / "overrides.json").exists() else {}
    n = len(saved.get("signals", {}).get("auto", []))
    assert main(root + ["export", "mini"]) == 0
    graph = json.loads((tmp_path / "mini" / "graph.json").read_text())
    assert len(graph["signals"]) == n
    assert main(root + ["signals", "mini", "--clear"]) == 0
    assert main(root + ["export", "mini"]) == 0
    assert json.loads((tmp_path / "mini" / "graph.json").read_text())["signals"] == []
