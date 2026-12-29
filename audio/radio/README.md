# Radio tracks

Player and builder guide: `docs/radio.md`.

Each station in `data/radio.json` plays its files from `audio/radio/<station id>/` (`.ogg`, `.mp3` or `.wav`, in
name order) when that folder has any; otherwise it plays a short generated placeholder loop. Only add music you
may use (original, or free-licensed with its credit added to `docs/third_party.md`).

## Your own music (MY MUSIC)

The last station, MY MUSIC, needs no rebuild: it plays the `.ogg`, `.mp3` and `.wav` files it finds when you tune
to it, in the device's Music folder (and its subfolders, one level deep) and in the game's `user://radio/`:

- Android: copy files to the phone's `Music/` folder (file manager, USB, or `adb push song.mp3 /sdcard/Music/`).
  The first time you tune to MY MUSIC the game asks for access to audio files; while it is denied the station
  shows NO ACCESS.
- PC: `~/Music` (Windows: your Music folder).

The station is skipped while it finds no files.
