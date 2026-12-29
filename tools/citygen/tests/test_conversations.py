import json
import threading
from pathlib import Path

import pytest

from citygen.editor.conversations import Conversations, validate_conversation
from citygen.editor.server import make_server
from test_editor import call

CTX = {"crews": ["velvet"], "missions": ["velvet_1"]}


def conv(**nodes):
    return {"id": "t", "speaker": {"name": "T"}, "nodes": nodes or {
        "start": {"lines": [{"text": "Hi", "mood": "happy"}],
                  "choices": [{"text": "Go", "if": {"not_done": ["velvet_1"], "respect_at_least": {"velvet": 5}},
                               "do": [{"start_mission": "velvet_1"}, {"end": True}]}]}}}


def test_a_good_conversation_is_valid():
    assert validate_conversation(conv(), CTX) == ([], [])


@pytest.mark.parametrize("edit, fragment", [
    (lambda c: c["nodes"]["start"]["choices"][0].update(next="nowhere"), "missing node"),
    (lambda c: c["nodes"]["start"]["lines"][0].update(mood="sleepy"), "unknown mood"),
    (lambda c: c["nodes"]["start"]["lines"][0].update(text=" "), "empty text"),
    (lambda c: c["nodes"]["start"]["choices"][0]["do"].append({"start_mission": "ghost"}), "unknown mission"),
    (lambda c: c["nodes"]["start"]["choices"][0]["do"].append({"respect": {"nobody": 3}}), "unknown crew"),
    (lambda c: c["nodes"]["start"]["choices"][0]["do"].append({"teleport": 1}), "unknown effect"),
    (lambda c: c["nodes"]["start"]["choices"][0]["if"].update(luck=1), "unknown condition"),
    (lambda c: c.update(id="../x"), "id:"),
    (lambda c: c["nodes"].pop("start"), "no start node"),
])
def test_bad_conversations_are_refused(edit, fragment):
    c = conv()
    edit(c)
    errors, _ = validate_conversation(c, CTX)
    assert any(fragment in e for e in errors), errors


def test_warnings_for_dead_ends_and_orphans():
    c = conv()
    c["nodes"]["start"]["choices"].append({"text": "Hmm"})
    c["nodes"]["lost"] = {"lines": [{"text": "x"}], "choices": []}
    errors, warnings = validate_conversation(c, CTX)
    assert not errors
    assert any("no next node" in w for w in warnings) and any("lost: nothing leads" in w for w in warnings)


@pytest.fixture
def served(built, tmp_path):
    out, _ = built
    root = tmp_path / "missions"
    (root / "streets" / "missions").mkdir(parents=True)
    (root / "streets" / "dialogue").mkdir()
    (root / "streets" / "pack.json").write_text(json.dumps({
        "id": "streets", "title": "Streets", "kind": "generic", "crews": [{"id": "velvet", "name": "V", "boss": "Rosa"}]}))
    (root / "streets" / "missions" / "velvet_1.json").write_text(json.dumps({"id": "velvet_1", "objectives": []}))
    (root / "streets" / "dialogue" / "payphone.json").write_text(json.dumps(conv() | {"id": "payphone"}))
    server = make_server(out, "127.0.0.1", 0, root)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    yield root, f"http://127.0.0.1:{server.server_address[1]}"
    server.shutdown()
    server.server_close()


def test_list_save_and_refuse(served):
    root, url = served
    state = json.loads(call(url, "GET", "/api/dialogue")[1])
    pack = state["packs"][0]
    assert pack["key"] == "generic:streets" and pack["missions"] == ["velvet_1"]
    assert "payphone" in pack["conversations"] and pack["required"] == ["velvet_boss"]
    new = conv() | {"id": "velvet_boss"}
    status, body = call(url, "PUT", "/api/dialogue", {"pack": pack["key"], "conversation": new})
    assert status == 200 and json.loads(body)["ok"]
    saved = json.loads((root / "streets" / "dialogue" / "velvet_boss.json").read_text())
    assert saved == new
    assert not list((root / "streets" / "dialogue").glob("*.tmp"))
    bad = conv() | {"id": "velvet_boss"}
    bad["nodes"]["start"]["choices"][0]["next"] = "zzz"
    status, body = call(url, "PUT", "/api/dialogue", {"pack": pack["key"], "conversation": bad})
    assert status == 422 and "missing node" in json.loads(body)["errors"][0]
    assert json.loads((root / "streets" / "dialogue" / "velvet_boss.json").read_text()) == new


def test_unknown_pack_cannot_be_written(served):
    root, url = served
    for key in ("generic:../x", "generic:nope", "x"):
        status, _ = call(url, "PUT", "/api/dialogue", {"pack": key, "conversation": conv()})
        assert status == 422
    assert not (root / "x").exists()


def test_delete_conversation(served):
    root, url = served
    key = "generic:streets"
    # velvet is a crew of the pack: its boss conversation cannot go
    boss = conv() | {"id": "velvet_boss"}
    assert call(url, "PUT", "/api/dialogue", {"pack": key, "conversation": boss})[0] == 200
    status, body = call(url, "DELETE", "/api/dialogue", {"pack": key, "id": "velvet_boss"})
    assert status == 422 and "needs its boss" in json.loads(body)["errors"][0]
    assert (root / "streets" / "dialogue" / "velvet_boss.json").exists()
    # the payphone one can: the game just stops ringing, and what only it started is flagged
    uses = json.loads(call(url, "POST", "/api/dialogue/uses", {"pack": key, "id": "payphone"})[1])
    assert uses["blocking"] == [] and any("payphone" in s for s in uses["soft"])
    assert not any("velvet_1" in s for s in uses["soft"])  # the boss conversation starts it too: still offered
    boss["nodes"]["start"]["choices"][0]["do"] = [{"end": True}]
    assert call(url, "PUT", "/api/dialogue", {"pack": key, "conversation": boss})[0] == 200
    uses = json.loads(call(url, "POST", "/api/dialogue/uses", {"pack": key, "id": "payphone"})[1])
    assert any("velvet_1 would no longer be offered" in s for s in uses["soft"])  # now only the payphone starts it
    assert call(url, "DELETE", "/api/dialogue", {"pack": key, "id": "payphone"})[0] == 200
    assert not (root / "streets" / "dialogue" / "payphone.json").exists()
    assert len(list((root / "streets" / ".trash").glob("*-dialogue-payphone.json.bak"))) == 1
    assert call(url, "DELETE", "/api/dialogue", {"pack": key, "id": "payphone"})[0] == 422
    assert call(url, "DELETE", "/api/dialogue", {"pack": key, "id": "../pack"})[0] == 422
