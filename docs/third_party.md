# Third-party material

| What | Where | Licence |
|---|---|---|
| Godot Engine | the engine (Docker image `barichello/godot-ci`) | MIT |
| Components built into the engine (FreeType, mbed TLS and others) | the engine; their notices are listed in CREDITS | each its own |
| Bangers font, The Bangers Project Authors | `assets/fonts/Bangers-Regular.ttf` (HUD, buttons, shop signs, billboards) | SIL Open Font License 1.1, `assets/fonts/Bangers-OFL.txt` |
| Leaflet 1.9.4, Volodymyr Agafonkin | `tools/citygen/src/citygen/editor/static/vendor/leaflet/` (editor only, not in the game) | BSD 2-Clause, `LICENSE` next to it |
| pyosmium / libosmium | citygen, reading OSM extract files (tool only, not in the game) | BSD 2-Clause / Boost Software License |
| OpenStreetMap data, © OpenStreetMap contributors | city packages built from OpenStreetMap, as content packs (not the shipped `bruma`, not `testtown`) | ODbL 1.0; credited on screen in the game |

Radio stations play generated placeholder loops (`core/audio/radio.gd`); real tracks go in `audio/radio/<station>/`.
Sound effects are generated from `data/sfx.json` (`core/audio/sfx.gd`); real files go in `audio/sfx/`
with their licence listed here. Billboard brands (`data/art.json`) are invented. Shop signs show category words, never real business names.
