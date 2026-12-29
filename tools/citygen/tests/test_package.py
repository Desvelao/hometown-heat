import json

import pytest

from citygen import testtown
from citygen.package import read_package, validate_chunk, validate_city, write_package


def _city(**over):
    city = {
        "id": "t", "name": "T", "bounds": {"min": [0, 0], "max": [10, 10]},
        "chunks": [{"id": "0_0", "file": "chunks/0_0.json"}],
        "spawn": {"position": [5, 1, 5], "heading_deg": 0},
    }
    city.update(over)
    return city


def test_round_trip(tmp_path):
    chunk = {"roads": [{"kind": "street", "width": 10, "points": [[0, 5], [10, 5]]}]}
    write_package(tmp_path, _city(), {"0_0": chunk})
    city, chunks = read_package(tmp_path)
    assert city["format"] == 1
    assert chunks["0_0"] == chunk


def test_spawn_outside_bounds():
    assert "spawn.position is outside the bounds" in validate_city({**_city(), "format": 1, "spawn": {"position": [50, 1, 5]}})


def test_bad_bounds_do_not_crash():
    errors = validate_city({**_city(), "format": 1, "bounds": {}})
    assert any("bounds" in e for e in errors)


def test_chunk_errors():
    errors = validate_chunk({
        "roads": [{"kind": "lane", "width": 0, "points": [[0, 0]]}],
        "buildings": [{"kind": "house", "height": -1, "footprint": [[0, 0], [1, 1]]}],
    })
    assert len(errors) == 6


def test_writer_refuses_invalid_packages(tmp_path):
    with pytest.raises(ValueError, match="does not match"):
        write_package(tmp_path, _city(), {"1_1": {}})


def test_testtown_layout():
    ctx = testtown.build_context(".")
    chunk = ctx["chunks"]["0_0"]
    assert validate_chunk(chunk) == []
    kinds = {r["kind"] for r in chunk["roads"]}
    assert kinds == {"highway", "avenue", "street", "alley"}
    assert len(chunk["ramps"]) == 2
    assert any(len(b["footprint"]) == 6 for b in chunk["buildings"]), "one L-shaped building"
    # No building may stand on a road: every footprint point keeps clear of every road's half width.
    for b in chunk["buildings"]:
        for x, z in b["footprint"]:
            for r in chunk["roads"]:
                (ax, az), (bx, bz) = r["points"]
                if ax == bx and min(az, bz) <= z <= max(az, bz):
                    assert abs(x - ax) >= r["width"] / 2, (b, r)
                if az == bz and min(ax, bx) <= x <= max(ax, bx):
                    assert abs(z - az) >= r["width"] / 2, (b, r)


def test_validate_checks_the_graph_and_missing_chunks(built, capsys):
    from citygen.cli import main
    out, _ = built
    assert main(["validate", str(out)]) == 0
    graph_file = out / "graph.json"
    data = json.loads(graph_file.read_text())
    data["edges"][0]["a"] = 999999
    graph_file.write_text(json.dumps(data))
    next((out / "chunks").iterdir()).unlink()
    assert main(["validate", str(out)]) == 1
    said = capsys.readouterr().err
    assert "graph: edge 0" in said and "missing" in said


def test_the_tests_cannot_reach_the_network():
    from citygen import osm
    with pytest.raises(AssertionError, match="network"):
        osm._get("https://overpass-api.de/api/interpreter")
