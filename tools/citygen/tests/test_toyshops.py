from shapely.geometry import box

from citygen.steps import gameplay


def _node(i, shop, lat):
    return {"type": "node", "id": i, "lat": lat, "lon": 0.0, "tags": {"shop": shop}}


def test_toy_shops_are_their_own_anchor_and_never_thinned(monkeypatch):
    monkeypatch.setattr(gameplay, "to_xz", lambda ctx, ll: [(c[1], c[0]) for c in ll])
    ctx = {"bounds_box": box(-100, -100, 100, 100),
           "osm": {"elements": [_node(1, "bakery", 0.0), _node(2, "toys", 1.0), _node(3, "toys", 2.0)]}}
    assert [a["type"] for a in gameplay.anchors(ctx)] == ["shop", "toyshop", "toyshop"]
