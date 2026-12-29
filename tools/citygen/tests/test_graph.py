import json
from collections import defaultdict

from citygen import graph, testtown
from citygen.package import read_package


def _road(kind, pts, oneway=False, width=8.0):
    r = {"id": "x", "kind": kind, "width": width, "points": pts}
    if oneway:
        r["oneway"] = True
    return r


def test_crossing_and_t_junction():
    g = graph.build([
        _road("street", [[-50, 0], [50, 0]]),
        _road("street", [[0, -50], [0, 50]]),               # crosses the first: a 4-way junction at (0, 0)
        _road("avenue", [[30, 0.4], [30, 60]]),             # ends 0.4 m short of the first road: snapped
        _road("path", [[-40, -40], [40, 40]]),              # not drivable: left out
    ])
    degree = defaultdict(int)
    for e in g["edges"]:
        degree[e["a"]] += 1
        degree[e["b"]] += 1
    junctions = {tuple(g["nodes"][n]) for n, d in degree.items() if d >= 3}
    assert (0.0, 0.0) in junctions
    assert (30.0, 0.0) in junctions, "the dangling end is snapped onto the road"
    assert len(g["edges"]) == 6, "3 pieces of the first street, 2 of the second, the avenue"
    assert all(e["kind"] != "path" for e in g["edges"])
    assert graph.validate(g) == []


def test_oneway_keeps_its_direction():
    g = graph.build([_road("street", [[0, 0], [100, 0]], oneway=True), _road("street", [[50, -20], [50, 20]])])
    one = [e for e in g["edges"] if e["oneway"]]
    assert len(one) == 2
    for e in one:
        assert g["nodes"][e["a"]][0] < g["nodes"][e["b"]][0], "west to east, as drawn"


def test_package_has_a_connected_graph(built):
    out, result = built
    city, _ = read_package(out)
    assert city["graph"] == "graph.json"
    g = json.loads((out / "graph.json").read_text())
    assert result["counts"]["lanes"] == len(g["edges"]) > 0
    # The fixture's avenue and street cross: everything drivable is one network.
    parent = list(range(len(g["nodes"])))

    def find(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i
    for e in g["edges"]:
        parent[find(e["a"])] = find(e["b"])
    roots = {find(e["a"]) for e in g["edges"]}
    assert len(roots) <= 2, "at most the clipped side street on its own"


def test_testtown_grid_is_one_network():
    g = graph.build(testtown.roads())
    parent = list(range(len(g["nodes"])))

    def find(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i
    for e in g["edges"]:
        parent[find(e["a"])] = find(e["b"])
    assert len({find(e["a"]) for e in g["edges"]}) == 1
    assert len(g["edges"]) > 40


def test_blocks_cut_traffic(built):
    from citygen import overrides, pipeline
    out, _ = built
    ov = overrides.empty()
    ov["blocks"] = [[[-120, -10], [120, -10], [120, 10], [-120, 10]]]  # over the whole avenue
    overrides.save(out / "overrides.json", ov)
    pipeline.export(out)
    g = json.loads((out / "graph.json").read_text())
    assert not any(e["kind"] == "avenue" for e in g["edges"])


def _cross(width=8.0, kind="street", extra=None):
    roads = [_road(kind, [[-100, 0], [100, 0]], width=width), _road(kind, [[0, -100], [0, 100]], width=width)]
    return graph.build(roads + (extra or []))


def test_auto_signals_picks_busy_junctions_only():
    g = _cross()
    nodes = graph.auto_signals(g)
    assert [tuple(g["nodes"][n]) for n in nodes] == [(0.0, 0.0)], "the 4-way junction, not the dead ends"
    assert graph.signal_points(g, nodes) == [[0.0, 0.0]]
    # a narrow T between two alleys is never lit; a narrow street T is not either (3 roads, narrow, no avenue)
    t = graph.build([_road("alley", [[-50, 0], [50, 0]], width=4.5), _road("alley", [[0, 0], [0, 50]], width=4.5)])
    assert graph.auto_signals(t) == []
    narrow_t = graph.build([_road("street", [[-50, 0], [50, 0]], width=6.0), _road("street", [[0, 0], [0, 50]], width=6.0)])
    assert graph.auto_signals(narrow_t) == []
    assert len(graph.auto_signals(narrow_t, min_width=6.0)) == 1, "a lower width bar lights it"
    avenue_t = graph.build([_road("avenue", [[-50, 0], [50, 0]], width=6.0), _road("street", [[0, 0], [0, 50]], width=6.0)])
    assert len(graph.auto_signals(avenue_t)) == 1, "an avenue is always busy enough"


def test_auto_signals_spacing_and_existing_lights():
    # two 4-way junctions 50 m apart on one long street
    roads = [_road("street", [[-100, 0], [150, 0]]), _road("street", [[0, -80], [0, 80]]), _road("street", [[50, -80], [50, 80]])]
    g = graph.build(roads)
    assert len(graph.auto_signals(g, spacing=80)) == 1
    assert len(graph.auto_signals(g, spacing=40)) == 2
    assert len(graph.auto_signals(g, spacing=40, max_count=1)) == 1
    assert graph.auto_signals(g, spacing=40) == graph.auto_signals(g, spacing=40), "deterministic"
    lit = graph.build(roads, [[0, 0]])
    assert [tuple(lit["nodes"][n]) for n in graph.auto_signals(lit, spacing=80)] == [], "a light 50 m away blocks the other"
    assert [tuple(lit["nodes"][n]) for n in graph.auto_signals(lit, spacing=40)] == [(50.0, 0.0)]


def test_a_bridge_over_a_road_is_no_junction():
    bridge = {**_road("street", [[-20, 0], [20, 0]]), "bridge": True}
    g = graph.build([
        _road("street", [[-60, 0], [-20, 0]]), bridge, _road("street", [[20, 0], [60, 0]]),  # its approaches
        _road("avenue", [[0, -50], [0, 50]]),  # passes underneath
        _road("street", [[20, -40], [20, 40]]),  # crosses the far end of the bridge at ground level
        _road("alley", [[10, 0.4], [10, 30]]),  # a ground alley ending just under the bridge
    ])
    degree = defaultdict(int)
    for e in g["edges"]:
        degree[e["a"]] += 1
        degree[e["b"]] += 1
    junctions = {tuple(g["nodes"][n]) for n, d in degree.items() if d >= 3}
    assert (0.0, 0.0) not in junctions, "no turning between levels"
    assert junctions == {(20.0, 0.0)}, "the bridge's end is a junction of the roads there"
    ends = {tuple(g["nodes"][n]) for n, d in degree.items() if d == 2}
    assert (-20.0, 0.0) in ends, "the approach leads onto the bridge"
