# Mission packs

Missions, crews and conversations are data. The quickest way to write them is the
[citygen editor](citygen.md#missions-conversations-and-story): make a city or open one, then

1. **Missions** tab: **New pack**, add a crew in **Pack settings and crews**, then **New mission**.
2. **Conversations** tab: write the crew's `<crew>_boss` conversation, with a choice that starts the mission.
3. **Play here** to try it, and share it in a [content pack](packs.md).

The rest of this page is the reference. Missions come in **packs**:

| Pack | Where | Plays on |
|---|---|---|
| generic | `missions/<pack>/` (shipped with the game, or in a content pack: `docs/packs.md`) | any map it is compatible with |
| map-specific | `cities/<city>/missions/<pack>/` (inside a city package) | that map only; may use its own places |

The game picks, in order: `--missions=<id>` (desktop) or the `mission_pack` setting, then a pack of the city's own
marked `"primary": true` (it replaces the generic story there), then a generic pack that lists the city in
`"default_for": ["<city id>"]`, then the first compatible generic pack without `default_for`. The player
can switch packs ON and OFF on the phone (**MISSIONS** app, with no job running; setting `mission_packs`): the list shows every pack for the map,
its own first, and why a pack does not fit or clashes with one that is on (`MissionPack.catalogue`). Packs that are on
play as one (`MissionPack.merged`: all crews, bosses, side jobs and payphone calls) and share one save,
`progress_<city>_all.json` (in the data folder), first filled from the pack played before. Their mission, conversation and crew ids
must therefore differ (`clashes_with`). With nothing switched on, or with `--missions=<id>`, one pack plays and keeps its
own save (`progress_<city>_<pack>.json`). Example map pack: `cities/testtown/missions/tour/`.

```
<pack>/
  pack.json         id, title, kind, crews, payphone_dialogue, side_jobs
  missions/*.json   one mission per file
  dialogue/*.json   one conversation per file (each crew needs <crew>_boss.json)
  lang/<lang>.json  optional: the pack's text in another language (lang/es.json for Spanish)
```

## pack.json

```json
{"id": "streets", "title": "Streets", "kind": "generic",
 "crews": [{"id": "velvet", "name": "Velvet Wheels", "boss": "Mama Rosa", "color": "#ff2d55",
            "portrait": {"initials": "MR", "color": "#ff2d55"}, "home": ["garage", "respray", "fuel"]}],
 "payphone_dialogue": "payphone",
 "side_jobs": [{"id": "side_race", "title": "Street Race", "giver": "phone", "repeat": true, "objectives": [...], "reward": {...}}]}
```

`kind` is `"generic"` or `"city:<city id>"`; `"primary": true` makes a map's own pack the default there. A crew's home is the first of its `home` place types the city has
(each crew a different one), else a road point; its boss stands there.

## Places

Every `place` in an objective is one of:

| Spec | Means | Packs |
|---|---|---|
| `{"type": ["market"], "fallback": ["shop", "road"], "pick": "nearest"}` | an anchor of the first type the city has; `pick`: `nearest`, `far` (300 m or more), `random`; `"road"` in the list always works | any |
| `{"crew_home": "velvet"}` | that crew's home | any |
| `{"road": {"min": 100, "max": 300}}` | a road point that far from the player (`min` 0: the road right where they are) | any |
| `{"anchor": "p3"}` | one anchor by id: OSM (`n123`) or added in the citygen editor (`p1`) | map-specific |
| `{"anchor": "paco_bar", "type": ["bar"], "fallback": ["road"]}` | that anchor where the city has it, else by type | any |
| `{"anchor": "market_office", "road": {"min": 30, "max": 80}}` | that anchor where the city has it, else a road point | any |

To position a generic pack's places on a map, add points of interest in the editor's **Map** tab and give each the id
the pack names (the Id field of a point you added). Moving a point keeps its id. A crew may name its home the same
way, `"anchor": "bar_faro"`, with `home` types as the fallback.

Places snap to the nearest road. A pack is compatible with a city when every place without a `road` fallback
can be found there (and the city has a road network).

## Missions

```json
{"id": "velvet_1", "crew": "velvet", "title": "Shopping List", "giver": "boss",
 "requires": {"done": ["wrong_number"], "respect": {"velvet": 0}},
 "objectives": [
   {"type": "get_car", "class": "sports", "place": {"road": {"min": 150, "max": 350}}, "text": "Steal the sports car"},
   {"type": "deliver", "place": {"crew_home": "velvet"}, "min_condition": 0.6, "text": "Bring it in one piece"}],
 "fail_if": ["car_destroyed", "busted", "wasted"],
 "reward": {"money": 1000, "respect": {"velvet": 10, "neon": -5}}}
```

`giver`: `payphone`, `boss` (started from a conversation) or `phone` (side jobs, `"repeat": true`). Every objective
has `text` and may have `time` (seconds, or `"auto"` from the road distance).

| Objective | Fields | Done when | Fails when |
|---|---|---|---|
| `goto` | `place`, `radius`, `need_car` | the player is there | time runs out |
| `get_car` | `class`, `place` | the player sits in the marked car (it spawns there) | the car is wrecked |
| `deliver` | `place`, `min_condition`, `explosive` | the mission car stops at the place | condition drops below the minimum (`explosive`: the car blows up too) |
| `race` | `checkpoints`, `spacing`, `need_car` | every checkpoint, in order | time runs out |
| `wreck` | `class`, `place` | the fleeing target is wrecked | it gets 400 m away |
| `tail` | `class`, `place`, `seconds`, `min`, `max` | `seconds` pass | closer than `min` for 3 s, or farther than `max` for 5 s |
| `escape` | `stars` | the wanted level is back to 0 (starts with `stars`) | busted |
| `clear` | `place`, `hostiles` | every armed hostile there is down (they shoot back within 24 m) | wasted |
| `defend` | `class`, `place`, `seconds`, `waves`, `per_wave` | the clock runs out with the vehicle at the place still whole (attackers come in waves and shoot it or you) | it is destroyed |
| `talk` | `dialogue`, `place` | the player talks to the person standing there (the crew's boss for `crew_home`) and the conversation closes; without `place` it is a phone call that opens at once | |
| `survive` | `stars`, `seconds` | `seconds` pass; the stars do not cool down meanwhile | busted |
| `collect` | `place`, `count`, `on_foot` | all `count` things are picked up, in any order | time runs out |
| `multi_drop` | `place`, `count`, `min_condition` | the mission car has stopped at all `count` places | condition drops below the minimum |
| `wait` | `place`, `seconds`, `radius`, `on_foot` | the player stays there `seconds`; leaving starts over | time runs out |
| `hit` | `place`, `name`, `armed`, `flees` | that person is down (shot, punched or run over) | they get 400 m away |
| `rampage` | `count`, `what` (`cars`, `people`, `any`) | the player has wrecked or knocked down `count` | time runs out |
| `stunt` | `amount`, `unit` (`metres`, `seconds`) | that much drifting in all | time runs out |
| `service` | `service` (`respray`, `upgrade`) | the respray is done, or an upgrade fitted | time runs out |
| `passenger` | `place`, `to`, `name`, `min_condition` | the person picked up at `place` is dropped at `to` | the car is wrecked or drops below the minimum, or they are hurt |
| `escort` | `class`, `place`, `to`, `waves`, `per_wave` | the escorted vehicle reaches `to` (it waits when you are 40 m behind) | it is destroyed |
| `chase` | `class`, `place` | the runner is boxed in and stopped for 2 s | it is wrecked, or gets 400 m away |
| `rivals` | `checkpoints`, `spacing`, `rivals`, `need_car` | every checkpoint before any rival | a rival finishes first |
| `shake` | `class`, `distance`, `seconds` | the follower has been farther than `distance` or out of sight for `seconds` | wasted |
| `ambush` | `class`, `place`, `cars` | you sit in the convoy's cargo car (battered to 40 % it stops and guards get out); it becomes the mission car | it blows up, or gets 400 m away |
| `rescue` | `place`, `to`, `name`, `min_condition`, `time` | an injured person lies at `place`; stop beside them 1.2 s and they are loaded, then stop at `to` (the hospital) | the car is wrecked, or drops below the minimum |
| `tow` | `place`, `to`, `class`, `time` | a broken-down car waits at `place` (`class`, else a random small car); stop a tow truck (data-only `with`: the classes that can tow, default `["tow"]`) beside it for 1.5 s and it is winched onto the hitch, then stop at `to` (a garage) to drop it off | the truck is wrecked |
| `fire` | `place`, `count`, `seconds` | `count` burning cars near `place` are all put out (stay within 14 m of each for 3 s; any vehicle will do) | a fire is left `seconds` and blows up |
| `crack` | `place`, `kind` (`lock`, `safe`), `difficulty` (0-4), `radius` | on foot at the place, the player picks the lock (tap each pin in its zone) or cracks the safe (turn the dial, SET each number); with SETTINGS › GAMEPLAY › LOCKPICKING off (the default) it passes on arrival. Failing gives a `break_in` crime and the player can try again | time runs out |
| `drill` | `skill` (`reverse`, `top_speed`, `brake_stop`, `handbrake_turn`, `horn`, `radio`), `amount` | the player does it: reverse that many metres, reach that speed (m/s), reach it and stop, spin 150° or more while sliding that many times, sound the horn or change the radio that many times (the horn passes on touch screens, which have no button) | |
| `rc_race` | `checkpoints`, `radius` | an RC car, spawned beside the player, has gone through every gate (placed on streets on a ring of `radius` m around the player, so inside its radio range) | the toy is lost (see below) or time runs out |
| `rc_deliver` | `place`, `item`, `return` | the RC car reaches `place`; with `return` it then comes back to the player | the toy is lost or time runs out |
| `rc_bomb` | `place`, `targets` (`car`, `thugs`), `count`, `radius` | the RC car blows up (HORN, or crashed hard enough to burn) within `radius` m of the target: a parked car, or `count` guards; the blast wrecks the car and knocks the guards down | it blows up elsewhere (a miss), or the toy is lost |
| `drone_recon` | `place`, `count`, `seconds`, `guards` | the drone has been within 25 m of each of `count` spots, at least 5 m up, for `seconds` | the toy is lost; with `guards`, watchers shoot a drone that is close and under 12 m |
| `any_of`, `all_of` | `objectives` | one, or all, of the objectives inside are done | one fails (`all_of`), or all do (`any_of`) |

`collect` and `multi_drop` take one `place` and find `count` different spots for it: distinct anchors for a kind of
place, road points to make up the number. `any_of` / `all_of` hold objectives that run at once; the group's `text`
is what the player reads, and `talk`, `race`, `rivals` and other groups cannot go inside.

### Remote control

`rc_race`, `rc_deliver`, `rc_bomb` and `drone_recon` hand the player a toy: the camera and the driving controls go to
an RC car (`data/remote.json`, a tiny `Car`) or a drone (`Drone`), and the player's own body stays put and can still be shot,
run over or busted. A `RemoteSession` (`core/remote/remote_session.gd`) gives the toy a battery (RC car 180 s, drone 120 s) and a radio
range (90 m and 140 m from the player; the signal fades from 60 % of it). The session ends, and the objective fails, when
the signal or battery runs out ("SIGNAL LOST", "BATTERY EMPTY"), the toy is destroyed ("RC DESTROYED") or the player lets
go (EXIT / ENTER button: "YOU LET GO OF THE TOY"). Place the targets inside the range: `place` roads of 35 to 100 m are
about right. A target beyond 85 % of the range (76 m for the car, 119 m for the drone), or one the
car could only reach by driving out of it, is moved to a road spot it can reach. Controls: GAS, BRAKE and steering as in a car; on the drone, DRIFT / SPACE climbs, HORN descends and it sinks
slowly when nothing is held; on an armed RC car, HORN (touch: BOOM) blows it up. Remote objectives cannot be inside
`any_of` / `all_of`. The generic pack `missions/toys/` (Gus' Hobby Shop) uses all four.

Any objective may also have:

| Field | Means |
|---|---|
| `optional` | with a `time`: running out skips the objective instead of failing (not `defend` or `survive`); inside `any_of` / `all_of` the part is dropped |
| `bonus_money` | paid on top when this objective is done |
| `checkpoint` | a failed mission taken again resumes here, with the mission car as it was (until the game closes) |
| `traffic` | multiplies the traffic while it runs (`0` none, `2` twice as much) |
| `hour` | sets the time of day, 0 to 24 |
| `time_scale` | multiplies an `"auto"` time limit (0.6 is tighter) |

Objective `text` may hold `{action}` tokens (`{brake}`, `{accelerate}`, `{drift}`, `{radio}`, `{phone}`...): the HUD
shows the control the player really uses (key, pad button or touch button, rebinds included). `Tutorial.fill` does it.

### Mission options

- `fail_if`: `car_destroyed`, `wanted` (a star is gained; not with `escape` or `survive`), `seen_shooting`,
  `left_car` (getting out of the mission car). Busted or wasted always fails a mission.
- `time_limit`: seconds for the whole mission.
- `bonus`: `{"money": 200, "respect": {"velvet": 5}, "time": 90, "min_condition": 0.9, "no_wanted": true}`; paid
  when every condition given holds.
- `reward`: besides `money` and `respect`, a `weapon` (`pistol`, `smg`) with optional `ammo`, and a `vehicle`
  class put in the safehouse garage (lost if the garage is full).

A failed mission can be taken again from its giver.

## Age ratings

The player's age profile (SETTINGS > PLAYER AGE, `ContentRules`, `data/content.json`) decides which missions are offered.
Nothing needs tagging by hand: a mission is offered only if every objective, groups included, is allowed.

| Objective | Rating | Offered to |
|---|---|---|
| `goto`, `get_car`, `deliver`, `race`, `talk`, `collect`, `multi_drop`, `wait`, `stunt`, `service`, `passenger`, `escort`, `rescue`, `tow`, `fire`, `drill`, `rc_race`, `rc_deliver`, `drone_recon` | `ok` | everyone |
| `wreck`, `tail`, `chase`, `escape`, `survive`, `defend`, `shake`, `rivals`, `crack` | `mild` | JUNIOR and up |
| `hit`, `rampage`, `clear`, `ambush`, `rc_bomb`, `deliver` with `explosive` | `all` | TEEN and up |

`escape`, `survive` and `shake` also need the police, so they are left out when the police are OFF; `rc_bomb` needs
EXPLOSIVES on. A mission or a whole pack may carry its own `"rating"` (`ok`, `mild`, `all`) to be held back further.
`MissionPack.restrict` drops what the profile does not allow, and the conversation choices that would start it, so the
phone, side jobs and generated jobs never see it; the pack menu says "not for the player's age" for a pack with nothing
left. The vigilante vehicle job becomes a patrol (only `goto`) unless the police are FULL. Ratings are mirrored in
`editor/missions.py` (`OBJECTIVE_RATING`, `mission_rating`): change both together.

With WORDING: KID the pack loads `lang/kid.<lang>.json` (English text to a younger wording in that language, `kid.en.json`
for English itself) over its normal table, so a mild mission can sound softer. Packs without one are unchanged.

## Generated side jobs

`pack.json` may list `job_templates`, shaped like side jobs. **NEW JOB** in the phone's JOBS app picks one the city can host and
rolls every number written as `[min, max]` (money in steps of 50). They are not recorded as done.

```json
{"id": "parcels", "title": "Parcel Run", "objectives": [
   {"type": "multi_drop", "place": {"road": {"min": 100, "max": 400}}, "count": [2, 4], "text": "Drop a parcel at every address"}],
 "reward": {"money": [300, 600]}}
```

The phone leaves out side jobs and templates the city cannot host (a `service` job in a city with no respray or
garage). Templates have no form in the editor: edit `pack.json` by hand.

## Vehicle jobs

Five jobs start from a vehicle, not from a pack (`data/jobs.json`, rules in `core/jobs/vehicle_jobs.gd`): **paramedic**
(ambulance: `rescue`), **firefighter** (fire truck: `fire`), **vigilante** (police car: `wreck`, `all_of`, `clear`) and
**trucker** (truck: `deliver`, `multi_drop`) and **tow operator** (tow truck: `tow`, two cars a round from level 6). Get in the vehicle, stop, and press HORN (or START under VEHICLE JOBS in the phone's JOBS app);
the phone also marks where each vehicle waits. A round is a generated mission tagged `vehicle_job` that fails when you
leave the vehicle or wreck it; passing one starts the next after two seconds. Every 3 rounds is a level (`rounds_per_level`),
harder and better paid each time (more patients, fires, enemies or drops; shorter times). Finishing level 10 pays the
job's `reward` once: money, a vehicle in the garage and a perk (paramedic `regen`, firefighter `fireproof`, vigilante
`armour`, trucker `haul`, +25 % pay, tow operator `respray`, free resprays). Rounds and rewards are saved in `Progress.jobs`. The vehicles wait at the job's `spawn`
place (anchors of the first type the city has, else a road) and now and then drive in traffic. SETTINGS › GAMEPLAY › VEHICLE JOBS
(on by default) turns it all off; earned perks stay.

## Conversations

```json
{"id": "velvet_boss", "speaker": {"name": "Mama Rosa", "portrait": {"initials": "MR", "color": "#ff2d55"}},
 "nodes": {
   "start": {"lines": [{"text": "Sweetheart!", "mood": "neutral"}],
             "choices": [{"text": "Got work?", "if": {"not_done": ["velvet_1"]}, "next": "job1"},
                         {"text": "Bye.", "do": [{"end": true}]}]},
   "job1": {"lines": [...], "choices": [{"text": "I'm in.", "do": [{"start_mission": "velvet_1"}, {"end": true}]}]}}}
```

Each line's `mood` (`neutral`, `happy`, `smug`, `serious`, `angry`) sets the face drawn in the portrait.

A line may carry its own `"speaker": {"name", "portrait"}` (someone else joins in). A choice with `"chat": true` is
small talk: it does not make the payphone ring or a boss show "!".

A `talk` conversation completes the objective however it ends, so every way out should be one the story can go on from.

Conditions (`if`): `done`, `not_done`, `respect_at_least {crew: n}`, `any_respect_at_least`, `money_at_least`.
Effects (`do`): `start_mission`, `money`, `respect {crew: n}`, `mark_done`, `end`. A payphone rings, and a boss
shows "!", while the start node offers a choice that leads somewhere.

## Languages

Write a pack in English. For each other language add `lang/<lang>.json`: one object mapping each English text
to its translation, e.g. `{"Pick up the parcel": "Recoge el paquete"}`. When the pack loads, every `text`,
`title`, `description` and `name` field with an entry is replaced (`MissionPack.translate`); a missing entry stays
in English. Leave out names that stay the same (crews, bosses). The game's own menus and HUD are in
`i18n/ui.csv`. `tests/unit/test_localization.gd` checks that the `streets` pack has Spanish for every text,
title and description.

The editor's **Translations** tab edits these tables: the pack's texts in reading order (pack, missions, then
conversations) beside their translation, with what each one is (line, choice, objective, title...) and where it is
used. It shows how many are still to do, lets you filter and search, lists entries whose English text changed or
vanished ("no longer in the pack") so you can delete or retype them, and **New language** starts an empty table.
Names (crews, speakers) are optional. Save refuses `%s`, `%d` or `{action}` that differ from the English, drops empty
translations and writes the table in the pack's order. `editor/translations.py` mirrors `MissionPack.translate`
(`TEXT_FIELDS`): change both together. The game offers English and Spanish; another language also needs the game's
own `language` setting and `i18n/ui.csv`.

## Previewing conversations

In the citygen editor, **Play** (Conversations tab) runs a conversation in the browser, saved or not, with the
missions done, respect and money you set. `editor/conversations.py` `play` mirrors `Dialogue`: change both together.

`make preview` (or DEV: CONVERSATIONS on the title screen of a debug build) opens the conversation preview: pick a
pack and a conversation, set the progress it should see (missions done, crew respect) and play it in the game's
dialogue box. Nothing is saved.

## Editing missions

The editor's **Missions** tab (`make citygen-edit CITY=<city>`) edits a pack's missions, side jobs and crews:

- A form per mission: giver, crew, what unlocks it, the objectives in order (each type shows its own fields, from
  the table above; the objectives inside `any_of` / `all_of` are edited as JSON), what makes it fail, the bonus and
  the reward. A mission given by `phone` is saved as a side job in
  `pack.json`; the others in `missions/<id>.json` (changing the giver moves it).
- Places show what they can resolve to **in the open city**: the matching anchors are ringed on the map, and a
  place the city cannot meet is flagged. The left column says whether the whole pack plays on this city, the same
  test as the phone's pack list. In a map-specific pack a place can be one of the city's anchors, picked on the map.
- **Pack settings and crews** edits the title, the payphone conversation and the crews (name, boss, portrait,
  colour, home place types). **New pack** makes an empty generic or map-specific pack.
- **Delete this whole pack** (Pack settings, "Danger zone") asks twice: a confirmation that says how many missions,
  conversations and translations go with it (and warns if it is the last generic pack or a map's default story), then
  you type the pack's folder name; the server refuses without it. The pack is first zipped to
  `<packs folder>/.trash/<time>-pack-<name>.zip` (`missions/.trash/` or `cities/<city>/missions/.trash/`; hidden,
  git-ignored, never exported) and the folder is only removed once the zip checks out. To restore, unzip it in the
  packs folder it came from. Players' saved progress for the pack stays in their save files, unused.
- Save refuses what the game would (`editor/missions.py` mirrors `MissionPack.validate` and `Places`: change both
  together). Warnings: an objective field its type does not use, a place this city lacks, and a boss or payphone
  mission no conversation starts (add `{"start_mission": id}` in the Conversations tab).
- Anchors come from the exported `city.json`: points of interest added in the Map tab appear here after Export.
- **Delete** (a saved mission, in the top bar) is refused while the pack would stop loading: another mission
  `requires` it or a conversation `start_mission`s it. Things that merely go stale (a conversation that checks
  whether it is done) are listed in the confirmation. A copy of what is deleted goes to
  `<pack>/.trash/<time>-mission-<id>.json.bak` (hidden, git-ignored, never exported); restore it by copying it back to
  `missions/<id>.json`. A side job is removed from `pack.json`. Its translations stay in `lang/` and show up as "no
  longer in the pack" in the Translations tab.

## Reading the story

The editor's **Story** tab draws a pack as a graph (read-only; edit in the other tabs, then Refresh): one lane per
crew, one column per step of the longest chain before a mission, missions and side jobs as boxes, and *events*
(ids a conversation marks done, such as a finale) as pills. A solid line means "needs done first"
(`requires.done`); a dashed one that a conversation only offers it after that (`if.done`, also along the way to a
node: a choice inside a node reached by a gated "Answer" is gated too). Respect gates show on the box. Click a
mission to light what it needs (orange) and unlocks (green), and to jump to it in the Missions or Conversations tab.

It lists problems: missions that wait for each other, a boss or payphone mission its conversation never offers, a
condition waiting for something nothing completes, and respect that nothing in the pack can earn (repeatable
missions count as unlimited; a choice that is itself gated by respect cannot be what earns it).
`editor/story.py` mirrors `Progress.available` and `Dialogue.check`.

## Editing conversations

`make citygen-edit CITY=<city>` opens the editor with a **Conversations** tab next to the map. It lists every pack
for that city (generic ones from `missions/`, the city's own from `cities/<city>/missions/`) and edits
`dialogue/<id>.json`: lines and moods, choices, `if` conditions, `do` effects and the speaker's portrait. It
also lists the `<crew>_boss` and payphone conversations a pack still needs. Save refuses what the game would
(`editor/conversations.py` mirrors `MissionPack.validate` and `Dialogue`: change both together) and warns about
dead ends and nodes nothing leads to. It rewrites the file as 2-space JSON, so a hand-formatted file is
reformatted on its first save. Translations (`lang/`) are not touched: new texts stay in English until added there.

**Delete** works like it does for missions (a copy goes to `.trash/`) and is refused for a crew's `<crew>_boss`
conversation, which the game needs. The confirmation warns when the payphone would stop ringing or a mission would no
longer be offered by any conversation.

## Adding a mission

1. Write `missions/<pack>/missions/<id>.json`.
2. Offer it: a choice in the boss's or payphone conversation with `{"start_mission": "<id>"}`, or list it under
   `side_jobs` for the phone.
3. `make check`: the pack is validated (unknown objectives, crews, missions or dialogue nodes are errors) and
   checked against both test cities.

For a map-only pack, put it under `cities/<city>/missions/<pack>/` with `"kind": "city:<city>"` and use
`{"anchor": "<id>"}` places, e.g. points of interest you add in the citygen editor (`make citygen-edit CITY=<city>`).
`make tool ARGS="validate cities/<city>"` checks its files.
