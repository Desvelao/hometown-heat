"""The mission route: distances, one-way streets and time flags."""
from citygen.editor.route import route, time_for

ROADS = [{"kind": "street", "width": 8, "points": [[0, 0], [200, 0]], "oneway": True},
         {"kind": "street", "width": 8, "points": [[200, 0], [200, 100], [0, 100], [0, 0]]}]
CITY = {"roads": ROADS, "spawn": {"position": [0, 1, 0]},
        "anchors": [{"id": "a", "type": "shop", "position": [0, 3]}, {"id": "b", "type": "bar", "position": [200, 3]}]}
MANIFEST = {"crews": [{"id": "c", "anchor": "a"}]}


def mission(*objectives):
    return {"giver": "boss", "crew": "c", "objectives": list(objectives)}


def test_distance_and_the_games_auto_limit():
    step = route(mission({"type": "goto", "place": {"anchor": "b", "type": ["bar"]}, "time": "auto"}), MANIFEST, CITY)["steps"][0]
    assert step["mode"] == "point" and step["distance"] == 200 and step["limit"] == step["estimate"] == time_for(200)
    assert step["flags"] == []


def test_one_way_makes_the_drive_longer_than_the_games_limit():
    out = route(mission({"type": "goto", "place": {"anchor": "b"}}, {"type": "goto", "place": {"crew_home": "c"}, "time": "auto"}),
                MANIFEST, CITY)["steps"][1]
    assert out["distance"] == 400 and out["limit"] == time_for(200)
    assert any("below" in f for f in out["flags"])


def test_random_places_and_phone_calls():
    steps = route(mission({"type": "talk"}, {"type": "talk", "place": {"road": {"min": 30, "max": 80}}},
                          {"type": "goto", "place": {"anchor": "b"}}), MANIFEST, CITY)["steps"]
    assert steps[0]["mode"] == "phone"
    assert steps[1]["range"] == [30, 80] and steps[1]["at"] is None
    assert steps[2]["distance"] is None and "random" in steps[2]["flags"][0]


def test_a_missing_place_is_flagged():
    assert route(mission({"type": "goto", "place": {"type": ["harbour"]}}), MANIFEST, CITY)["steps"][0]["mode"] == "missing"


def test_a_destination_adds_its_leg():
    step = route(mission({"type": "passenger", "place": {"anchor": "b"}, "to": {"crew_home": "c"}}), MANIFEST, CITY)["steps"][0]
    assert step["distance"] == 600 and step["estimate"] == time_for(600)


def test_groups_are_not_routed():
    steps = route(mission({"type": "all_of", "objectives": []}, {"type": "goto", "place": {"anchor": "b"}}), MANIFEST, CITY)["steps"]
    assert "not routed" in steps[0]["flags"][0] and steps[1]["distance"] is None
