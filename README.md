# city-missions

Top-down open-world crime game. It ships with an invented city, Port Bruma; real cities generated
from OpenStreetMap, and other missions, are added as [content packs](docs/packs.md).
Godot 4.7.2 game (GDScript) for Android and PC. Everything builds inside Docker, on the
[`barichello/godot-ci`](https://hub.docker.com/r/barichello/godot-ci) image; nothing but Docker and `make` is
needed on the host.

![Driving by the harbour](docs/images/driving_day.png)
![Patrol cars answering a wanted level](docs/images/police.png)

## Install

Download from the repository's **Releases** page. `SHA256SUMS` lists the checksum of every file
(`sha256sum -c --ignore-missing SHA256SUMS`).

| Platform | File | How |
|---|---|---|
| Android | `.apk` | open it on the phone and allow your browser or file manager to install apps (`.aab` is for app stores) |
| Debian, Ubuntu (x86_64) | `-linux.deb` | `sudo apt install ./<file>.deb` |
| Fedora, openSUSE (x86_64) | `-linux.rpm` | `sudo dnf install ./<file>.rpm` (openSUSE: `sudo zypper install`); it is not signed |
| Other Linux (x86_64) | `-linux.tar.gz` | unpack it (`tar xzf <file>`) and run the game inside |
| | `-linux.x86_64` | the same, unpacked: `chmod +x` it, then run it |
| Windows (x86_64) | `-windows.exe` | run it; it is not signed, so SmartScreen warns: **More info**, **Run anyway** |

A newer APK installs over the previous release and keeps your saves. A development build is signed with another key:
uninstall it first.

Playing the game: see the [player manual](docs/manual.md).

## Commands

```bash
make image            # build the Docker images (once, and after Dockerfile changes)
make check            # app.properties in sync, parse-check every script, unit tests, smoke test
make dev              # every debug build below: Android, Linux and Windows
make dev-android      # debug APK in dist/<game>-<version>-<yyyymmddhhmm>.apk (versionName `<version>-YYYYMMDDHHmm`, versionCode `yyMMddHH`)
make dev-linux        # Linux build in dist/
make dev-windows      # Windows build in dist/
make install          # install the newest APK on a phone (adb in the container)
make emulator         # emulator APK (x86_64, OpenGL renderer) installed on the running emulator (start it with -gpu host)
make run              # run the newest Linux build
make editor           # Godot editor from the container on your X11 display (Linux)
make release          # every release build below: Android, Linux and Windows
make release-android  # signed APK and AAB (needs signing, see below)
make release-linux    # Linux release build in dist/, plus its .tar.gz, .deb and .rpm
make linux-packages   # only the .tar.gz, .deb and .rpm, from the Linux build already in dist/
make release-windows  # Windows release build in dist/
make tool ARGS="--help"   # the citygen tool (tools/citygen)
make tool-test        # its pytest suite
make preview          # conversation preview tool (Linux, X11)
make play             # play on your X11 display: make play ARGS="--mission=faro_1"
make packs            # zip the content packs of your local packs/ into dist/packs/
make citygen-edit     # citygen's web editor on http://localhost:8765 (CITY=<id> opens one)
make models           # build the Comic 3D model pack with Blender (tools/modelkit, its own image)
make models-review    # the same, plus review sheets (build/models/, build/preview/)
make model-test       # the model kit's own tests
make props            # write app.properties and the version into the Godot files
make icon             # redraw the app icon
make smoke            # load the main scene headless
make clean            # remove build outputs and Godot's cache
make help             # every target
```

Without `make`: `docker compose run --rm dev scripts/check.sh`.

## Name, id and version

The game's name and Android id live only in `app.properties` (`APP_NAME`, `APP_ID`, `APP_URL`); this README
does not repeat them, so renaming the game is a one-line change.

`scripts/app_props.py` copies them into `project.godot` and `export_presets.cfg` before every export (`make props`
does it by hand, `make check` fails if they are out of step). After changing the name, `make icon` redraws the app
icon (it carries the initials). The version is the latest `## [x.y.z]` release in
`CHANGELOG.md`, or `APP_VERSION_NAME` / `APP_VERSION_CODE` from the environment; the Android version code is
`(major*10000 + minor*100 + patch) * 100 + stage`, where the stage is 99 for a release, 60+N for `-rc.N`, 30+N for
`-beta.N` and N for `-alpha.N`, so each upload is higher than the one before. Code reads them through `AppInfo` (`core/app/app_info.gd`).

## Playing

The game opens on the title screen (`scenes/title.tscn`); PLAY starts `scenes/test_drive.tscn`: free roam in a city
package (Port Bruma, or one from a pack). You start in a car; get out, walk, and take any parked car along the streets. Traffic follows the real streets (one-way
ones too) and people walk the sidewalks. Dragging a driver out of a car, taking a car in view or running
someone over raises the wanted level (stars, top right). The police answer it: a patrol car at one star,
roadblocks from two, ramming from three, armoured vans and spike strips from four, a helicopter at five.
Stars only cool down outside the search circle (on the minimap) and out of their view cones; a respray shop (city garages, $100) clears them. Officers bust you
on foot, police cars box in a stopped car (BUSTED: back at the police station); crash a car until it burns
and explodes with you inside, or get run over (WASTED: back at the hospital). Either costs 10 % of your cash.

| Action | Keyboard | Gamepad | Touch |
|---|---|---|---|
| Accelerate / brake, reverse | W / S, arrows | A or RT / X or LT | GAS / BRAKE |
| Walk (on foot) | W / A / S / D, arrows | left stick | joystick |
| Run (on foot) | Space | B or RB | RUN |
| Get in / out of the nearest car | F or Enter | Y | ENTER / EXIT |
| Steer | A / D, arrows | left stick, d-pad | joystick, left half of the screen |
| Handbrake (drift) | Space | B or RB | DRIFT |
| Next vehicle class (development builds) | Tab | D-pad up | |
| Back to the spawn | R | Back | |
| Graphics quality (development builds; also in SETTINGS) | G | | |
| Talk (next to a boss or a payphone) | F or Enter | Y | ENTER |
| Phone: apps (maps, jobs, missions, contacts) | P | Right stick click | PHONE |
| Punch / shoot (auto-aims at the nearest person in front) | Ctrl or K | X | FIRE |
| Next weapon | Q | LB | WEAPON |
| Horn (starts a vehicle job; blows up an armed RC car) | H | LB | |
| Toy gun (while your own toy is out) | K or Ctrl | D-pad up | FIRE |
| Toy bomb or charge (while your own toy is out) | B | D-pad down | DROP / BOOM |
| Radio: next station / off | T | D-pad down | RADIO |
| Siren on / off (police, ambulance, fire truck) | V | L3 | SIREN |
| Pause (resume, settings, quit to the title) | Esc | Start | II (or Android back) |

Every key and gamepad button above except the debug ones (vehicle class, city, quality) can be changed in
SETTINGS › CONTROLS, from the title screen or the pause menu. SETTINGS also has the language and a page each for
SOUND (music and effects volume), GRAPHICS (quality, vehicles, night lights), GAMEPLAY (weather, jobs,
puzzles and more), TOUCH SCREEN (the touch controls' visibility, size and hand, and tilt steering) and ACCESSIBILITY.

The look is comic: cel shading with halftone shadows, black outlines,
facades with windows and street props (trees, lamps, shop awnings, billboards), all generated by rules.
Low quality (G) turns off shadows and halftone and shows fewer shop signs.

Touch controls show on touch screens (`touch_controls` setting: auto, on, off); tilt steering is the
`tilt_steering` setting (off by default). Vehicle classes and their handling are data: `data/vehicles.json`.

### Player age and the parent PIN

Choosing a younger age (at first run, or in SETTINGS > PLAYER AGE) asks for a 4-digit parent PIN, typed twice. The
PIN is needed to make the game more mature again; after three wrong tries the keypad waits longer each time. There
is **no recovery** in the game: a forgotten PIN is reset by clearing the app's data (Android: Settings > Apps >
the game > Storage > Clear data; PC: delete `settings.json` in the game's user data folder), which also resets the
other settings.

## Cities, missions and packs

The game includes **Port Bruma**, an invented port town with every kind of place (police, hospital, fire station,
fuel, shops, market, harbour, garages, respray, payphones, safehouses, car dealer, toy shop, bars, butcher, farms),
and these mission packs: **Harbour Lights** (Port Bruma's own story, the default there), **Streets**, **Remote
Control** and **Driving School**. `make tool ARGS="bruma"` rewrites the city from `tools/citygen/src/citygen/bruma.py`.

Everything else comes as content packs copied to the device; the title screen's **PACKS** shows where. On Android
that is `Android/media/<app id>/packs`; on Linux and Windows the `packs` folder of the game's user data, which
`GAME_PACKS_DIR` (packs only) or `GAME_DATA_DIR` (everything) can move. See `docs/packs.md`.

## The city

A day lasts 24 minutes: windows light up and lamps and lanterns glow at night, when the streets empty (industrial
areas most). Traffic stops at traffic lights taken from OpenStreetMap, the busiest areas have the most cars and
people, and railways, tram lines, bridges and zebra crossings come from the map too. Spend money at weapon shops
(the city's shops, "AMMO"), on engine and armour upgrades at the respray garage, and keep up to three cars in the
safehouse garage, where you also save the game (position, time, weapons, garage). Hidden bribe tokens take a star
off. The radio (T) has three stations of generated placeholder music; real tracks go in `audio/radio/<station>/`.
The last station, MY MUSIC, plays your own `.ogg` / `.mp3` / `.wav` files from the device's Music folder (phone:
`Music/`, PC: `~/Music`; one level of subfolders), with no rebuild; on Android it asks for audio access first.
More in [radio and your own music](docs/radio.md).

## Missions

In Port Bruma, Nora at the Bar El Faro and Old Teo on the El Molino farm have work for you. In Streets, answer
the ringing payphone to start the story, meet the three crews' bosses (they show "!" when they have
work), and take side jobs on the phone (P, JOBS). Each crew has four jobs; finish a crew's line and the payphone asks
you to pick a side. Jobs pay money and earn respect; progress is saved per city and mission pack. The phone's
MISSIONS app follows the running job (objectives, time left), gives it up, and switches packs when none runs; CONTACTS
shows your respect with each crew and MAPS marks a spot for the GPS. Debug builds add a DEVELOPER app: start any
mission, vehicle job or street event, spawn vehicles, and set health, shield, stars, money, weapons, weather and time. On foot you punch, or shoot with weapons from pick-ups on the sidewalks (cash, health, armour,
pistol, SMG); armed police fire back from three stars, and busted or wasted you lose your weapons. Missions are data in packs that play on any compatible map, or ship with one map: `docs/missions.md`.

Five vehicle jobs start from a vehicle waiting at its place in the city (the phone's JOBS app marks where): get in,
stop and press HORN (H, LB) or START in the JOBS app. **Paramedic** (ambulance: take the injured to hospital),
**firefighter** (fire truck: put out burning cars), **vigilante** (police car: wreck criminals' cars), **trucker**
(truck: deliver cargo) and **tow operator** (tow truck: stop beside a broken-down car to winch it onto the hitch, then
tow it to a garage; two cars a round from level 6). Each has ten levels of three rounds, harder and better paid each
time. Finishing level 10 pays $5000 once (vigilante, trucker and tow operator also put their vehicle in your garage)
and gives a perk: health that refills, cars that never burn, armour at the start of every job, 25 % more pay, or free
resprays for the tow operator. SETTINGS › GAMEPLAY › VEHICLE JOBS turns them off.

## citygen: real cities from OpenStreetMap

`tools/citygen` turns an OpenStreetMap area into a city package (`cities/<id>/`, format in
[cities/format.md](cities/format.md)), or an empty one to draw by hand. The [citygen guide](docs/citygen.md) covers
creating and editing maps, missions and every command.

```bash
make tool ARGS="build --bbox 41.3995,2.1520,41.4075,2.1625 --id gracia --name Gracia"
make citygen-edit CITY=gracia      # http://localhost:8765
make play CITY=gracia
```

The title screen picks the city (or `--city=<id>` on desktop; in debug builds also NEXT CITY in the phone's DEVELOPER app, under
WORLD); the choice is remembered.
Generated packages hold OpenStreetMap data under the ODbL: the game credits "© OpenStreetMap contributors" on
screen; check the share-alike terms before distributing packages on their own.

## 3D models

People and vehicles are the Comic 3D models in `models/comic3d/`, built from code with Blender: the sources are in
`tools/modelkit/models/` (never edit a `.glb`); `make models` rebuilds them and `make models-review` also renders
sheets to check them by eye (`tools/modelkit/docs/review.md`).

## Tests

- `tests/unit/test_*.gd`: pure logic, every `test_*` method runs (`extends "res://tests/test_case.gd"`, then
  `check`, `eq`, `near`).
- `tests/smoke.gd`: runs the main scene for a few frames; any script error fails it.
- `tests/integration/*.gd`: each plays the real scenes headless (one SceneTree script per file), also in `make check`.

## Documentation

The site is built from `docs/`, this README and the changelog with MkDocs (`mkdocs.yml`), in its own image.

```bash
make docs          # build into build/docs-site, failing on broken links
make docs-serve    # http://127.0.0.1:8000
make screenshots   # retake docs/images/ from the game
```

A final release tag publishes it with [mike](https://github.com/jimporter/mike) to the `gh-pages` branch (GitHub
Pages): one version per `x.y` line, which its newest patch release replaces, and `latest` for the newest line.
Once, after the first release, set **Settings > Pages** to deploy from the `gh-pages` branch.

## Release signing

```bash
make keystore         # creates release.keystore + keystore.env (git-ignored); back both up
make release-android  # dist/<game>-<version>.apk and .aab
```

Or set `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`, `GODOT_ANDROID_KEYSTORE_RELEASE_USER` and
`GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD`. A release without signing fails on purpose. Losing the key means an
installed app can no longer be updated. The first AAB build downloads Gradle and creates `android/` (~1 GB,
git-ignored).

## Releases

`.github/workflows/ci.yml` runs `make ci` on every push and pull request and uploads the debug APK and PC builds (Linux also as `.tar.gz`, `.deb` and `.rpm`).
`.github/workflows/release.yml` builds and publishes a GitHub Release when a tag is pushed:

1. Add repository secrets: `SIGNING_KEYSTORE_BASE64` (`base64 -w0 release.keystore`), `SIGNING_KEY_ALIAS`
   (`release`), `SIGNING_STORE_PASSWORD` (from `keystore.env`).
2. Move the `Unreleased` entries in `CHANGELOG.md` under a new `## [x.y.z] - date` heading.
3. `git tag v1.2.3 && git push origin v1.2.3`. Pre-release tags (`-rc.N`, `-beta.N`, `-alpha.N`) create a
   pre-release.

Third-party fonts, libraries and map data: `docs/third_party.md`.
