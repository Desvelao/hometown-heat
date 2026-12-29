# Content packs

The game ships one invented city (Port Bruma) and its missions. Any other city or mission set is a **content pack**:
files you copy to the device. No rebuild is needed.

## Installing a pack

Copy the pack (a `.zip`, or a folder) into the packs folder, then open **PACKS** on the title screen and press
**RESCAN**. That screen always shows the folder in use on your device, what was found in it and why a pack did not load.

| Platform | Packs folder |
|---|---|
| Android | `Android/media/<app id>/packs` on the shared storage (`APP_ID` in `app.properties`) |
| Linux | `~/.local/share/godot/app_userdata/<game name>/packs` |
| Windows | `%APPDATA%\Godot\app_userdata\<game name>\packs` |

On Android the folder is made the first time the game runs. Copy to it with a file manager, a USB cable or
`adb push my.zip /sdcard/Android/media/<app id>/packs/`. Android deletes it when the game is uninstalled.

On Android 11 and later the game keeps a private copy of the folder (Android does not let it read files copied there
by other apps the ordinary way), so a pack takes about three times its size.

Removing a pack removes its city from the list; saves stay, and come back if the pack does.

## Moving the game's data (Linux and Windows)

| What | Environment variable | Command line |
|---|---|---|
| Everything the game reads and writes: settings, saves, `radio/`, `packs/`, `packs_cache/` | `GAME_DATA_DIR` | `--data-dir=<dir>` |
| Packs only | `GAME_PACKS_DIR` | `--packs-dir=<dir>` |

```bash
GAME_DATA_DIR=/mnt/games/data ./game.x86_64
./game.x86_64 --packs-dir=$HOME/my-packs
```

The command line beats the environment, which beats the default. A relative folder is taken from where the game was
started. A folder that cannot be used falls back to the default, and the PACKS screen says so. Saves are not moved:
copy them yourself if you want them in the new data folder. Android gives apps no way to set these.

## Specification (format 1)

### Layout

```
my-pack/                     or my-pack.zip with the same content (one top folder is fine too)
  package.json               the manifest
  cities/<city>/             any number of city packages
    city.json
    chunks/<id>.json
    graph.json
    missions/<pack>/         mission packs for this city only
  missions/<pack>/           mission packs for any city they fit
```

A pack needs at least one city or mission pack. A city follows the [city package format](../cities/format.md), and a
mission pack the [mission format](missions.md).

### package.json

```json
{"format": 1, "id": "my-pack", "title": "My Pack", "version": "1.0.0"}
```

| Field | Meaning |
|---|---|
| `format` | `1`. The game refuses any other number. |
| `id` | the pack's identifier |
| `title` | the name the PACKS screen shows |
| `version` | optional, your own numbering |

`make packs` requires `format`, `id` and `title`. The game itself falls back to the file name for `id` and `title`.

### Names

| What | Rule |
|---|---|
| City folder | lowercase letters, digits, `-`, `_`. It is the city's id. |
| Mission pack `id` in `pack.json` | only `a-z`, `0-9` and `_`: it is part of the save file's name |

### Conflicts

What the game ships wins over a pack with the same city or mission folder name, and so does an earlier pack. Folders
are read first, then zips, each in alphabetical order. The PACKS screen says what was left out.

### Limits and safety

- Packs are data only. No script or resource in a pack is ever loaded.
- From a zip only `.json` and `.md` files are unpacked, and entries with absolute paths or `..` are skipped.
- A zip may unpack to 512 MB in all, with no file over 32 MB. A bigger one is refused.
- Zips are unpacked into `packs_cache/` in the data folder, again only when the zip changes.

## Making a pack

This example makes a small invented city, gives it two streets and packs it. Run it in the project folder (see
[citygen](citygen.md) to set it up).

1. Create the city inside the pack:

    ```bash
    make tool ARGS="--root packs/demo/cities build --bbox 40.000,-3.000,40.004,-2.995 --id demotown --name Demotown --blank"
    ```

2. Draw its streets in the editor, then press **Export**:

    ```bash
    make citygen-edit CITY=demotown ROOT=packs/demo/cities MISSIONS=packs/demo/missions
    ```

3. Add the manifest, `packs/demo/package.json`:

    ```json
    {"format": 1, "id": "demo", "title": "Demo Pack", "version": "1.0.0"}
    ```

4. Try it, then build the zip:

    ```bash
    make play CITY=demotown ARGS="--packs-dir=res://packs"
    make packs                                                  # -> dist/packs/demo.zip
    ```

`make packs` puts only `.json` and `.md` files in the zip, and leaves out citygen's `source/` cache, `.trash/` and
`overrides.json`.

### Working on a pack here

Keep the sources under `packs/<name>/`: the folder is git-ignored and never exported into the game, so real maps and
personal content stay on your machine. Tests of what is in them go in `test_local_*` files, ignored too.

```bash
make tool ARGS="--root packs/<name>/cities export <city>"   # citygen on a pack's city
make citygen-edit CITY=<city> ROOT=packs/<name>/cities MISSIONS=packs/<name>/missions
```
