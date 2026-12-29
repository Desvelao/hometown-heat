# Modding and development

Everything here changes the game itself, so you [build it from its sources](development.md). Without building, you
can add cities and missions with [content packs](packs.md); packs cannot change the files below.

## Data files

Content is JSON in `data/`, loaded when the game runs. Run `make check` after a change.

| File | What is in it |
|---|---|
| `vehicles.json` | vehicle classes: price, speed, acceleration, braking, steering, grip, toughness, mass, size, colour, engine sound, siren, rider |
| `weapons.json` | weapons: price, damage, range, fire rate, ammunition, accuracy, age rating, the shapes held in the hand |
| `shop.json` | what weapon shops sell besides weapons, with prices |
| `characters.json` | the wardrobe: name, price and a colour per part |
| `toys.json` | the RC car and drone, their parts and the toy gun |
| `remote.json` | how the RC car drives |
| `jobs.json` | the vehicle jobs: vehicle, where it waits, levels, pay and reward |
| `events.json` | street events: how often, pay, what age level they need and what replaces them |
| `content.json` | what each age level allows |
| `radio.json` | the radio stations ([more](radio.md#music-for-the-built-in-stations)) |
| `sfx.json` | the generated sound effects; real recordings go in `audio/sfx/` |
| `art.json` | billboard and sign texts, all invented |
| `credits.json` | the credits screen |

A new vehicle class needs a 3D model of exactly its size, or the tests fail.

## Adding a language

The game has English and Spanish. For another one:

1. Add a column for it to `i18n/ui.csv`, the game's menus and HUD. Keep `%s`, `%d` and `{action}` as in English.
2. Run `make import`, and add the compiled file to `locale/translations` in `project.godot`.
3. Add the language code to `LANGUAGES` in `core/settings/game_settings.gd` and its name to `LANGUAGE_NAMES` in
   `core/ui/settings_menu.gd`.
4. Translate each mission pack with `lang/<code>.json` ([mission languages](missions.md#languages)).

## 3D models

People and vehicles are built from code with Blender, in its own Docker image. Sources are in
`tools/modelkit/models/`, results in `models/comic3d/`; never edit a `.glb` by hand.

```bash
make models          # build every model
make models-review   # and render sheets to check them by eye
make model-test      # the model kit's own tests
```

`tools/modelkit/README.md` describes the model format.
