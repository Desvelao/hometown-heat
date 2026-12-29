import json
import threading

from citygen.editor.story import analyse
from test_editor import call

MANIFEST = {"payphone_dialogue": "payphone", "crews": [{"id": "velvet", "name": "V", "color": "#ff2d55"}, {"id": "neon", "name": "N", "color": "#00ffcc"}]}


def mission(mid, crew="velvet", giver="boss", done=(), respect=None, reward=None, **extra):
    req = {"done": list(done)}
    if respect:
        req["respect"] = respect
    return {"id": mid, "crew": crew, "title": mid.upper(), "giver": giver, "requires": req, "objectives": [],
            "reward": reward or {}, **extra}


def conv(cid, *choices):
    return {"id": cid, "nodes": {"start": {"lines": [], "choices": list(choices)}}}


def start(mid, **cond):
    return {"text": "ok", "if": cond, "do": [{"start_mission": mid}, {"end": True}]}


def ids(res, key="issues"):
    return [i["text"] for i in res[key]]


def test_chain_layers_lanes_and_edges():
    ms = [mission("a", giver="payphone", crew=""), mission("b", done=["a"]), mission("c", done=["b"]), mission("n1", crew="neon", done=["a"])]
    cv = {"payphone": conv("payphone", start("a")), "velvet_boss": conv("velvet_boss", start("b"), start("c")),
          "neon_boss": conv("neon_boss", start("n1"))}
    res = analyse(MANIFEST, ms, cv)
    by = {n["id"]: n for n in res["nodes"]}
    assert [by[x]["layer"] for x in "abc"] == [0, 1, 2] and by["n1"]["layer"] == 1
    assert by["a"]["lane"] == "_general" and by["b"]["lane"] == "velvet" and by["n1"]["lane"] == "neon"
    assert {(e["from"], e["to"]) for e in res["edges"]} == {("a", "b"), ("b", "c"), ("a", "n1")}
    assert [l["id"] for l in res["lanes"]] == ["velvet", "neon", "_general"]
    assert res["issues"] == [] and by["b"]["offered_by"] == ["velvet_boss"]


def test_same_lane_and_layer_stack():
    res = analyse(MANIFEST, [mission("a"), mission("b")], {"velvet_boss": conv("velvet_boss", start("a"), start("b"))})
    assert sorted(n["slot"] for n in res["nodes"]) == [0, 1] and res["lanes"][0]["rows"] == 2


def test_conversation_gate_and_events():
    ms = [mission("a", giver="payphone", crew="")]
    finale = {"text": "x", "if": {"done": ["a"], "any_respect_at_least": 40}, "do": [{"mark_done": "finale"}, {"respect": {"velvet": 50}}]}
    res = analyse(MANIFEST, ms, {"payphone": conv("payphone", start("a"), finale)})
    by = {n["id"]: n for n in res["nodes"]}
    assert by["finale"]["kind"] == "event" and by["finale"]["lane"] == "_events" and by["finale"]["gates"] == ["any crew ≥ 40"]
    assert {"from": "a", "to": "finale", "kind": "conversation", "label": "payphone"} in res["edges"]
    assert any("something asks for 40 respect" in t for t in ids(res))  # the finale's own 50 cannot count: it is behind the gate


def test_problems_are_reported():
    ms = [mission("a"), mission("b", done=["c"]), mission("c", done=["b"]), mission("d", crew="neon", respect={"neon": 30}),
          mission("e", giver="payphone", crew="")]
    cv = {"velvet_boss": conv("velvet_boss", start("a"), start("d", done=["ghost"])), "payphone": conv("payphone")}
    text = " | ".join(ids(analyse(MANIFEST, ms, cv)))
    assert "wait for each other" in text and "b, c" in text
    assert "e: no conversation starts it" in text
    assert "d: given by the boss, but neon_boss does not offer it" in text
    assert "waits for 'ghost'" in text
    assert "asks for 30 respect with neon" in text


def test_respect_that_can_be_earned_is_fine():
    ms = [mission("a", reward={"respect": {"neon": 20}}), mission("b", reward={"respect": {"neon": 15}}),
          mission("d", crew="neon", respect={"neon": 30})]
    cv = {"velvet_boss": conv("velvet_boss", start("a"), start("b")), "neon_boss": conv("neon_boss", start("d"))}
    assert analyse(MANIFEST, ms, cv)["issues"] == []
    ms[0]["reward"] = {"respect": {"neon": 5}}
    assert analyse(MANIFEST, ms, cv)["issues"] != []
    ms[0].update(repeat=True, reward={"respect": {"neon": 5}})  # a repeatable job can be farmed
    assert analyse(MANIFEST, ms, cv)["issues"] == []


def test_served(built, tmp_path):
    from citygen.editor.server import make_server
    out, _ = built
    root = tmp_path / "missions" / "p"
    (root / "missions").mkdir(parents=True)
    (root / "dialogue").mkdir()
    (root / "pack.json").write_text(json.dumps({**MANIFEST, "id": "p", "title": "P", "side_jobs": [mission("job", giver="phone", crew="")]}))
    (root / "missions" / "a.json").write_text(json.dumps(mission("a")))
    (root / "dialogue" / "velvet_boss.json").write_text(json.dumps(conv("velvet_boss", start("a"))))
    server = make_server(out, "127.0.0.1", 0, tmp_path / "missions")
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        status, body = call(f"http://127.0.0.1:{server.server_address[1]}", "GET", "/api/story")
    finally:
        server.shutdown()
        server.server_close()
    pack = json.loads(body)["packs"][0]
    assert status == 200 and {n["id"] for n in pack["nodes"]} == {"a", "job"} and pack["issues"] == []
    assert next(n for n in pack["nodes"] if n["id"] == "job")["side"]


def test_a_choice_inherits_the_conditions_of_the_way_to_it():
    # like the payphone: "Answer" is offered once a is done and respect is 40; the finale is marked inside the next node
    cv = {"payphone": {"id": "payphone", "nodes": {
        "start": {"lines": [], "choices": [start("a"), {"text": "Answer", "if": {"done": ["a"], "any_respect_at_least": 40}, "next": "finale"}]},
        "finale": {"lines": [], "choices": [{"text": "Velvet", "do": [{"mark_done": "finale"}, {"respect": {"velvet": 50}}]}]}}}}
    res = analyse(MANIFEST, [mission("a", giver="payphone", crew="", reward={"respect": {"velvet": 45}})], cv)
    by = {n["id"]: n for n in res["nodes"]}
    assert by["finale"]["gates"] == ["any crew ≥ 40"] and by["finale"]["layer"] == 1
    assert {"from": "a", "to": "finale", "kind": "conversation", "label": "payphone"} in res["edges"]
    assert res["issues"] == []  # 45 from mission a reaches the 40 asked


def test_two_ways_in_keep_only_what_both_ask():
    cv = {"c": {"id": "c", "nodes": {
        "start": {"lines": [], "choices": [{"text": "x", "if": {"done": ["a", "b"]}, "next": "m"}, {"text": "y", "if": {"done": ["a"]}, "next": "m"}]},
        "m": {"lines": [], "choices": [{"text": "go", "do": [{"start_mission": "z"}]}]}}}}
    res = analyse(MANIFEST, [mission("a"), mission("b"), mission("z", giver="payphone", crew="")], cv)
    assert {(e["from"], e["to"]) for e in res["edges"]} == {("a", "z")}


def test_a_gate_that_repeats_a_requirement_is_one_edge():
    ms = [mission("a", giver="payphone", crew=""), mission("b", done=["a"])]
    res = analyse(MANIFEST, ms, {"payphone": conv("payphone", start("a")), "velvet_boss": conv("velvet_boss", start("b", done=["a"]))})
    assert [(e["from"], e["to"], e["kind"]) for e in res["edges"]] == [("a", "b", "requires")]
