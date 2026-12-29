from citygen.steps import buildings, gameplay, land, roads


def test_road_kinds_follow_the_plan_table():
    assert roads.classify({"highway": "motorway"}) == "highway"
    assert roads.classify({"highway": "secondary"}) == "avenue"
    assert roads.classify({"highway": "residential"}) == "street"
    assert roads.classify({"highway": "living_street"}) == "alley"
    assert roads.classify({"highway": "pedestrian"}) == "path"
    assert roads.classify({"highway": "steps"}) is None
    assert roads.classify({"highway": "residential", "tunnel": "yes"}) is None
    assert roads.classify({"highway": "pedestrian", "area": "yes"}) is None
    assert roads.classify({"highway": "service", "service": "parking_aisle"}) is None


def test_road_widths():
    assert roads.width("avenue", {"lanes": "4"}) == 13.8
    assert roads.width("street", {"width": "9.5 m"}) == 9.5
    assert roads.width("street", {}) == roads.DEFAULT_WIDTH["street"]
    assert roads.width("street", {"width": "1"}) == roads.MIN_WIDTH["street"]


def test_building_kind_and_height():
    assert buildings.kind({"building": "apartments"}) == "residential"
    assert buildings.kind({"building": "yes", "shop": "bakery"}) == "commercial"
    assert buildings.kind({"building": "yes", "amenity": "school"}) == "civic"
    assert buildings.kind({"building": "warehouse"}) == "industrial"
    assert buildings.height("residential", {"building:levels": "5"}) == 17.0
    assert buildings.height("office", {"height": "42 m"}) == 42.0
    assert buildings.height("office", {}) == buildings.DEFAULT_HEIGHT["office"]
    assert buildings.height("civic", {"height": "nonsense"}) == buildings.DEFAULT_HEIGHT["civic"]


def test_area_and_anchor_tags():
    assert land.area_kind({"leisure": "park"}) == "park"
    assert land.area_kind({"natural": "water"}) == "water"
    assert land.area_kind({"place": "square"}) == "plaza"
    assert land.area_kind({"amenity": "school"}) is None
    assert gameplay.anchor_type({"amenity": "clinic"}) == "hospital"
    assert gameplay.anchor_type({"shop": "car_repair"}) == "garage"
    assert gameplay.anchor_type({"leisure": "marina"}) == "harbour"
    assert gameplay.anchor_type({"shop": "bakery"}) == "shop"
    assert gameplay.anchor_type({"amenity": "bench"}) is None
