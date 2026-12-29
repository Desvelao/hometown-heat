"""editor/places.py mirrors core/missions/places.gd."""
from citygen.editor.places import Roads

EW = [{"kind": "street", "width": 8, "points": [[0, 0], [100, 0]]}, {"kind": "path", "width": 3, "points": [[50, 2], [60, 2]]}]


def test_snap_ignores_paths():
    assert Roads(EW).snap([55, 3]) == [55.0, 0.0]


def test_people_stand_on_the_points_side():
    roads = Roads(EW)
    assert roads.roadside([50, 9]) == [50.0, 5.6]
    assert roads.roadside([50, -9]) == [50.0, -5.6]


def test_a_spot_on_the_line_goes_across_the_road():
    assert Roads(EW).roadside([50, 0]) == [50.0, -5.6]  # as Vector2.orthogonal() in the game
    ns = [{"kind": "street", "width": 8, "points": [[0, 0], [0, 100]]}]
    assert Roads(ns).roadside([0, 50]) == [5.6, 50.0]


def test_no_roads():
    assert Roads([]).snap([1, 2]) == [1, 2] and Roads([]).roadside([1, 2]) == [1, 2]
