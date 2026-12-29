# citygen: make your own cities

citygen turns a piece of the real world, taken from [OpenStreetMap](https://www.openstreetmap.org), into a city the
game can play, or lets you draw an invented one. It has a command line and a web editor, both running in Docker.

## What it does

- Generates roads (with widths, one-way streets and bridges), buildings with heights, parks, water, plazas,
  railways, tram lines, trees, street lamps, awnings, zebra crossings and traffic lights.
- Finds places such as police stations, hospitals, fuel stations, shops and harbours, which missions use.
- Builds the road network the traffic and the police drive on.
- Lets you change anything, and keeps your changes when you download the map again.
- Writes and edits missions, conversations and their translations for the city.

## Before you start

You need Git, Docker with Compose and `make` on Linux, and a copy of the project. Nothing else is installed on your
computer.

```bash
git clone <the repository's URL> game
cd game
make image      # once: builds the Docker images
```

## Your first city

1. Generate a neighbourhood, by name or by a box of coordinates (`south,west,north,east` in degrees). This is the
   only step that needs the network.

    ```bash
    make tool ARGS="build --bbox 41.3995,2.1520,41.4075,2.1625 --id gracia --name Gracia"
    ```

2. Open it in the editor at <http://localhost:8765>:

    ```bash
    make citygen-edit CITY=gracia
    ```

3. Play it (Linux with X11):

    ```bash
    make play CITY=gracia
    ```

The city is the folder `cities/gracia/`, and the game lists it on the title screen when you run it from the sources.
To give it to somebody else, put it in a [content pack](packs.md).

!!! tip "How big?"
    A square of about 1 km plays well. The limit is 0.2 degrees a side (about 20 km), and a few kilometres is
    already heavy for a phone.

## Creating a map

| You want | Command |
|---|---|
| A real place by name | `build --city "Gràcia, Barcelona" --id gracia` |
| A real area by coordinates | `build --bbox S,W,N,E --id gracia` |
| A whole city from a [Geofabrik](https://download.geofabrik.de) extract | `build --geofabrik europe/spain/cataluna --city "Gràcia, Barcelona" --id gracia` |
| Your own `.osm`, `.osm.pbf` or Overpass JSON file | `build --osm-file area.osm.pbf --bbox S,W,N,E --id gracia` |
| An invented city, drawn by hand, offline | `build --bbox S,W,N,E --id mytown --blank` |

Run each as `make tool ARGS="..."`. The id is lowercase letters, digits, `-` and `_`.

In the editor, the **New area** tab does the same: search a place, drag a rectangle (or take the current view), give
it a name and an id, and press **Generate city**. It always creates a new city. The area of an existing city does not
change, because your points of interest are placed relative to it.

`build` keeps what it downloaded in `cities/<id>/source/`. Run it again to rebuild offline, or with `--refresh` to
download again. Your edits are kept.

## Editing the map

Open the **Map** tab. Click a road, building or area to change its kind, height, width or name, or to delete it.
Then **Save** and **Export**: the game only sees exported changes.

| Task | How |
|---|---|
| Draw a road, building or area | **Draw road / building / area**, click the corners, double-click or Enter to finish. Backspace removes the last corner, Esc cancels. A building can be two clicks (a rectangle). |
| Place corners freely | Hold Alt. Otherwise corners snap to nearby corners, and roads snap to other roads to make junctions. |
| Reshape | Select it and drag the square handles. Drag a small round handle to add a corner, right-click a corner to remove it. **Reset shape** restores a generated one. |
| One-way streets and bridges | Checkboxes on a road; **Reverse direction** flips a one-way. |
| Width of every road | The **Road width** slider, 50 % to 200 %. |
| Remove everything in a zone | **Block area**, click the corners, **Finish**. |
| Start point | **Set spawn**, click the map. Drag the arrow to adjust it. |
| Jumps | **Add ramp**. |
| Trees, lamps, awnings, lanterns, crossings | Turn on the **Props** layer; **Add prop**, or select one to move, change or delete it. |
| Traffic lights and crossings | **Auto-place traffic lights** and **Auto-place crosswalks**, or add and remove them one by one. |
| Trace real streets | **OSM background** (online), or **Aerial photo** (Spain only, adds the PNOA credit). |

Undo is Ctrl+Z, save is Ctrl+S. The **Find** view of the sidebar searches places, characters, props and ramps, and
draws a mission's route with distances and time limits.

### Points of interest

Missions and jobs look for places by type, so give your city the ones you need. Use **Add POI**, or:

```bash
make tool ARGS="poi add gracia --type safehouse --name Home --at 120,-40 --price 3000 --slots 2"
make tool ARGS="poi list gracia"
```

Positions are metres from the centre of the area: `x` to the east, `z` to the south. `poi move` and `poi remove` take
the id that `poi list` shows.

| Type | Used for |
|---|---|
| `police`, `hospital` | where you come back after being busted or wasted, and vehicle jobs |
| `safehouse` | saving, garage and wardrobe; `price` 0 means yours from the start |
| `respray` | losing the police, upgrades |
| `shop`, `toyshop`, `dealer` | weapons, remote-control toys, cars |
| `payphone` | missions that ring |
| `fire_station`, `fuel`, `market`, `harbour`, `garage`, `bar`, `butcher`, `farm` | missions and jobs |

Any other lowercase word is your own type.

### Adding data OpenStreetMap lacks

These are optional, for a city that is already built, and your edits are kept.

```bash
make tool ARGS="import gracia catastro --municipality 14007"   # Spain: buildings from the Catastro
make tool ARGS="import gracia places"                          # shops and places from Overture Maps
make tool ARGS="import gracia places --remove"                 # undo an import
```

The Catastro code is the one in its INSPIRE download list. Imported places get category names only, never business
names, and add no police, hospitals or respray shops.

### Where your edits go

Generated files (`city.json`, `chunks/`, `graph.json`) are never edited by hand. Your changes are in
`cities/<id>/overrides.json`, applied on top of the downloaded data on every export, so keep that file. The
[city package format](../cities/format.md) describes the output.

## Missions, conversations and story

The other tabs of the editor work on [mission packs](missions.md): generic ones from `missions/`, and the city's own
in `cities/<city>/missions/`.

| Tab | What you do there |
|---|---|
| **Missions** | Create a pack and crews; a form per mission with its objectives, places (ringed on the map), rewards and fail conditions. |
| **Conversations** | Lines, moods, choices, conditions and effects. **▶ Play** runs one in the browser. |
| **Story** | The pack as a graph of what unlocks what, with the problems it finds. |
| **Translations** | The pack's texts beside their translation, with what is still missing. |

**Play here** gives you a `make play` command that starts the game at a spot (`--at=x,z`) or in a mission
(`--mission=<id>`). Nothing is saved in such a run.

## Commands

All run as `make tool ARGS="<command>"`. `--root <folder>` before the command works on cities somewhere else than
`cities/`, such as a pack's. `--help` works on each.

| Command | Does | Options |
|---|---|---|
| `build` | OpenStreetMap to a city | `--city` or `--bbox`, `--id`, `--name`, `--osm-file`, `--geofabrik`, `--refresh`, `--force`, `--blank` |
| `export <id>` | applies your edits and writes the city (offline) | |
| `import <id> catastro\|places` | adds data, then rebuilds | `--municipality`, `--remove` |
| `poi list\|add\|move\|remove <id>` | points of interest | `--type`, `--name`, `--at`, `--price`, `--slots` |
| `spawn <id>` | moves the start point | `--at x,z`, `--heading` (0 = north, positive turns left) |
| `signals <id>` | traffic lights at busy junctions | `--min-degree`, `--min-width`, `--spacing`, `--max`, `--clear`, `--dry-run` |
| `crosswalks <id>` | zebra crossings at junctions | the same as `signals` |
| `edit [<id>]` | the web editor | `--host`, `--port`, `--missions` |
| `validate <folder>` | checks a city and its missions | |
| `bruma`, `testtown` | rewrite the bundled city and the test map | `--out` |

After `poi`, `spawn`, `signals` or `crosswalks`, run `export`.

## Map data and credits

OpenStreetMap data is under the [ODbL](https://www.openstreetmap.org/copyright). The game shows "© OpenStreetMap
contributors" for every city made from it, and each imported source adds its own credit. Keep them if you share a
city. Before sharing one with Catastro data, read its licence: the download feed allows free use with credit, but the
service metadata asks for authorisation to redistribute modified data.

## Troubleshooting

| Problem | Try |
|---|---|
| "has edits (overrides.json) made for another area" | Build with the same `--bbox`, or use another `--id`. `--force` moves every edit. |
| "area too large" | Pick a smaller box. |
| The download fails | OpenStreetMap's servers can be busy: try again, or use `--geofabrik` or `--osm-file`. |
| A mission pack does not fit the city | The **Missions** tab says which place is missing; add it as a point of interest. A blank city also needs roads. |
| The game shows the old map | Press **Export** in the editor. |
