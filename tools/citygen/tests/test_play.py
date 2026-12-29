"""The conversation player, on Port Bruma's own story."""
import json
from pathlib import Path

from citygen.editor.conversations import play

DIALOGUE = Path(__file__).resolve().parents[3] / "cities" / "bruma" / "missions" / "harbour_lights" / "dialogue"


def conv(name):
    return json.loads((DIALOGUE / f"{name}.json").read_text(encoding="utf-8"))


def pick(c, turn, text):
    index = next(x["index"] for x in turn["choices"] if x["text"] == text and not x["why"])
    return play({"conversation": c, "state": turn["state"], "node": turn["node"], "choice": index})


def test_a_job_is_offered_and_started():
    c = conv("faro_boss")
    turn = play({"conversation": c})
    hidden = {x["text"]: x["why"] for x in turn["choices"] if x["why"]}
    assert hidden["What else is there?"] == ["needs faro_1 done"]
    turn = pick(c, turn, "Need a hand?")
    turn = pick(c, turn, "I'm in.")
    assert turn["end"] and turn["start_mission"] == "faro_1"


def test_state_gates_a_choice():
    turn = play({"conversation": conv("faro_boss"), "state": {"done": ["faro_1"]}})
    assert any(x["text"] == "What else is there?" and not x["why"] for x in turn["choices"])


def test_lines_name_their_speakers():
    c = {"speaker": {"name": "A"}, "nodes": {"start": {"lines": [{"text": "hi"}, {"speaker": {"name": "B"}, "text": "yo"}]}}}
    assert [line["name"] for line in play({"conversation": c})["lines"]] == ["A", "B"]


def test_effects_change_the_state():
    c = {"speaker": {"name": "A"}, "nodes": {"start": {"lines": [{"text": "hi"}], "choices": [
        {"text": "go", "do": [{"money": -900}, {"respect": {"x": 5}}, {"mark_done": "f"}]}]}}}
    turn = play({"conversation": c, "choice": 0})
    assert turn["state"] == {"done": ["f"], "respect": {"x": 5}, "money": 0} and turn["end"]


def test_a_hidden_choice_cannot_be_picked():
    assert not play({"conversation": conv("faro_boss"), "choice": 1})["ok"]
