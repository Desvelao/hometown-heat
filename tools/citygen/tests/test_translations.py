import json
import threading

import pytest

from citygen.editor.translations import validate_table
from test_editor import call


@pytest.fixture
def served(built, tmp_path):
    from citygen.editor.server import make_server
    out, _ = built
    root = tmp_path / "missions" / "p"
    for d in ("missions", "dialogue", "lang"):
        (root / d).mkdir(parents=True)
    (root / "pack.json").write_text(json.dumps({
        "id": "p", "title": "Pack", "crews": [{"id": "v", "name": "Velvet", "boss": "Rosa"}],
        "side_jobs": [{"id": "job", "title": "Quick job", "giver": "phone", "objectives": [{"type": "goto", "text": "Go to %s"}]}]}))
    (root / "missions" / "m1.json").write_text(json.dumps({
        "id": "m1", "title": "First", "giver": "boss", "crew": "v", "objectives": [{"type": "goto", "text": "Go there"}]}))
    (root / "dialogue" / "v_boss.json").write_text(json.dumps({"id": "v_boss", "speaker": {"name": "Rosa"}, "nodes": {"start": {
        "lines": [{"text": "Hello", "mood": "happy"}], "choices": [{"text": "Hi", "do": [{"end": True}]}]}}}))
    (root / "lang" / "es.json").write_text(json.dumps({"Hello": "Hola", "Old text": "Viejo"}))
    server = make_server(out, "127.0.0.1", 0, tmp_path / "missions")
    threading.Thread(target=server.serve_forever, daemon=True).start()
    yield root, f"http://127.0.0.1:{server.server_address[1]}"
    server.shutdown()
    server.server_close()


def test_strings_in_reading_order_with_context(served):
    _, url = served
    pack = json.loads(call(url, "GET", "/api/lang")[1])["packs"][0]
    strings = {s["text"]: s for s in pack["strings"]}
    assert list(strings) == ["Pack", "Velvet", "Quick job", "Go to %s", "First", "Go there", "Rosa", "Hello", "Hi"]
    assert strings["Hello"]["kinds"] == ["line"] and strings["Hi"]["kinds"] == ["choice"] and strings["Go there"]["kinds"] == ["objective"]
    assert strings["Velvet"]["optional"] and strings["Rosa"]["optional"] and not strings["Hello"]["optional"]
    assert strings["Rosa"]["where"] == ["v_boss"] and strings["Go to %s"]["where"] == ["pack", "job"]
    assert pack["tables"] == {"es": {"Hello": "Hola", "Old text": "Viejo"}}


def test_save_orders_drops_empty_and_keeps_stale(served):
    root, url = served
    table = {"Old text": "Viejo", "Hi": "Hola", "Hello": "¡Hola!", "Go there": "Ve allí", "First": "  "}
    status, body = call(url, "PUT", "/api/lang", {"pack": "generic:p", "lang": "es", "table": table})
    assert status == 200 and json.loads(body)["saved"] == 4
    saved = json.loads((root / "lang" / "es.json").read_text())
    assert list(saved) == ["Go there", "Hello", "Hi", "Old text"] and "First" not in saved
    assert not list((root / "lang").glob("*.tmp"))


def test_markers_must_match():
    assert validate_table({"Go to %s": "Ve a %s", "{action} to talk": "{action} para hablar"}) == []
    assert any("%s" in e for e in validate_table({"Go to %s": "Ve allí"}))
    assert any("{action}" in e for e in validate_table({"{action} to talk": "Pulsa para hablar"}))
    assert validate_table({"Go to %s": "  "}) == []  # empty is just "not translated"
    assert validate_table({"a": 3}) and validate_table([])


def test_refusals_and_new_language(served):
    root, url = served
    before = (root / "lang" / "es.json").read_text()
    bad = {"pack": "generic:p", "lang": "es", "table": {"Go to %s": "Ve allí"}}
    status, body = call(url, "PUT", "/api/lang", bad)
    assert status == 422 and (root / "lang" / "es.json").read_text() == before
    for lang in ("en", "../x", "ESP", ""):
        assert call(url, "PUT", "/api/lang", {"pack": "generic:p", "lang": lang, "table": {}})[0] == 422
    assert call(url, "PUT", "/api/lang", {"pack": "generic:nope", "lang": "es", "table": {}})[0] == 422
    assert call(url, "POST", "/api/lang/new", {"pack": "generic:p", "lang": "es"})[0] == 422
    assert call(url, "POST", "/api/lang/new", {"pack": "generic:p", "lang": "ca"})[0] == 200
    assert json.loads((root / "lang" / "ca.json").read_text()) == {}
