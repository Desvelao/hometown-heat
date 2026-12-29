# City package format (version 1)

A city package is a folder that citygen writes (`make tool ARGS="build ..."`, or `testtown` for the test map and `bruma` for the city the game ships)
and the game loads at runtime (`core/city/city_package.gd`). Both sides validate it. The writer is
`tools/citygen/src/citygen/package.py`.

A package lives in `cities/<id>/` of the game, or in `cities/<id>/` of a content pack (`docs/packs.md`).

```
cities/<id>/
  city.json          manifest                                    (generated: do not edit by hand)
  chunks/<id>.json   one per chunk                               (generated)
  overrides.json     your edits, applied on every export         (hand/editor-made, tracked)
  missions/<pack>/   optional map-specific mission packs         (docs/missions.md)
  source/            osm.json download cache + base.json         (git-ignored, .gdignore'd, not exported)
```

Coordinates are metres in a local projection: `[x, z]`, x east, z south (Godot's -z is north), y up.
Headings are degrees: 0 faces north (-z), positive turns left (counter-clockwise seen from above), the same
convention as Godot's `rotation.y`.

## city.json

| Key | Type | Meaning |
|---|---|---|
| `format` | int | `1` |
| `id`, `name` | string | folder id and display name |
| `attribution` | string | shown in the credits and city select (for OSM data: "© OpenStreetMap contributors") |
| `bounds` | `{min: [x, z], max: [x, z]}` | playable area; the game walls it off |
| `chunk_size` | number | chunk edge in metres (citygen: 256) |
| `chunks` | `[{id, file, bounds, density, industrial}]` | every chunk and its file, relative to the package; `density` (0..1, built-up share) and `industrial` (share of built area) set traffic and people by area |
| `spawn` | `{position: [x, y, z], heading_deg}` | where a new game starts |
| `anchors` | `[{id, type, name, position: [x, z]}]` | places missions refer to by type. Known types: police, hospital, fuel, shop, market, harbour, garage, respray, payphone, safehouse, dealer (a car dealer), toyshop (sells RC cars, drones and their parts; without one the game picks a shop), fire_station, bar, butcher, farm; any other lowercase identifier (`[a-z][a-z0-9_]*`) is a custom point of interest |
| anchor extras | `price`, `slots` | optional on `safehouse` anchors: its price in dollars (default 0 = free, owned from the start) and how many cars its garage holds (default 3); `price` and `slots` pass through POIs in `overrides.json` |
| `source` | `{bbox: [s, w, n, e], origin: [lat, lon]}` | optional: the OSM area and projection origin (generated cities) |
| `graph` | string | optional: the traffic road network file, `graph.json` |

## graph.json

The drivable network (highway, avenue, street, alley) for traffic, built on every export from the final
roads, so edits and blocked areas apply:
`{"nodes": [[x, z], ...], "edges": [{"a", "b", "kind", "width", "oneway", "points": [[x, z], ...]}], "signals": [node, ...]}`.
`signals` are junctions with traffic lights (OSM `highway=traffic_signals` within 15 m of a junction of 3+ roads). Cities without OSM lights get them from `overrides.json` `signals` (`add`, `remove`, `auto`: lists of `[x, z]` points snapped the same way); `citygen signals <city>` or the editor's *Auto-place traffic lights* fills `auto` from the road shapes (4-way junctions, avenues, wide roads, spaced apart).
Edges run between junctions; a one-way edge is driven from `a` to `b` only.

## chunks/&lt;id&gt;.json

| Key | Items |
|---|---|
| `roads` | `{kind, width, points: [[x, z], ...], name?, oneway?, bridge?}`; kind: highway, avenue, street, alley, path; one-way roads are stored in their driving direction; bridges get parapets |
| `rails` | `{kind, points}`; kind: rail (track bed) or tram (tracks in the street) |
| `buildings` | `{kind, height, footprint: [[x, z], ...]}` (outline, any winding, may be concave); kind: residential, commercial, office, industrial, civic |
| `ramps` | `{position: [x, z], heading_deg, length, width, height}`: a wedge rising in the heading direction |
| `areas` | `{kind, polygon: [[x, z], ...]}`; kind: park, water, plaza; `water` sinks cars and drowns people, except on roads and their sidewalks (bridges included) |
| `props` | street furniture, by `type`: `tree {position, size}`, `lamp {position, heading_deg}` (the arm points along the heading, over the road), `awning {position, heading_deg, width, label, color}` (on a building wall, facing out; `label` is a category word such as BAKERY, never a business name), `lantern {position, heading_deg, width, color}`, `crossing {position, heading_deg, width}` (zebra stripes across the road; from OSM crossings, or placed by `citygen crosswalks` / the editor's Auto crosswalks, kept in `overrides.json` `crossings.auto`) |

Every road, building, area and anchor may carry an `id` (OSM `w123`/`n45`/`r6`, or `p1`/`r1` for ones you
added); a road or area cut by chunk edges keeps the same id in every chunk. Chunks are only listed when they
hold something.

Anything else in a file is ignored, so newer citygen versions can add keys without breaking older games;
a breaking change bumps `format`.
