# Radio and your own music

The car radio plays while you drive. Switch stations with **T** (gamepad: D-pad down, touch: **RADIO**); after the
last station the radio goes off. Each station carries on where you left it when you get back in. Its volume is the
music volume in **SETTINGS**.

The game has three stations, **RADIO POW!**, **NEON FM** and **DOCK 88**, which play generated placeholder music,
and **MY MUSIC**, which plays your own files.

## Playing your own music

Copy your files to your music folder, then tune to **MY MUSIC**. Nothing has to be installed or rebuilt.

| Platform | Folders |
|---|---|
| Android | the phone's `Music/` folder |
| Windows | your Music folder, and `radio/` in the game's data folder |
| Linux | `~/Music` (your Music folder), and `radio/` in the game's data folder |

The data folder is `%APPDATA%\Godot\app_userdata\<game name>\` on Windows and
`~/.local/share/godot/app_userdata/<game name>/` on Linux; [it can be moved](packs.md#moving-the-games-data-linux-and-windows).

```bash
cp ~/Downloads/*.mp3 ~/Music/                  # Linux
adb push song.mp3 /sdcard/Music/               # Android, from a computer
```

- **Formats:** `.ogg`, `.mp3` and `.wav`.
- **Subfolders:** one level is read, so `Music/rock/song.mp3` plays and `Music/rock/live/song.mp3` does not.
  Folders whose name starts with a dot are skipped.
- **Order:** the files in `radio/` first, then your Music folder; in each, the folder's own files by name, then its
  subfolders by name. The list then starts again. Number the files (`01 ...`, `02 ...`) to set the order.
- **Titles:** the subtitle shows the file name, with `_` and `-` as spaces.
- **New files:** the folders are read again each time you tune to the station.

### Android permission

The first time you tune to MY MUSIC, Android asks for access to your audio files. It is the only permission the game
asks for. While it is refused the station shows **MY MUSIC: NO ACCESS**; you can grant it later in Android's
settings, under the game's permissions.

## Problems

| Problem | Cause and fix |
|---|---|
| MY MUSIC is not offered | No file was found: check the folder, the format and how deep the file is. |
| **NO ACCESS** | Grant the audio permission in Android's settings. |
| A file is skipped | The game cannot read it: convert it to `.ogg` or `.mp3`. |

## Music for the built-in stations

This needs building the game from its sources. A station plays the files of `audio/radio/<station id>/`
(`pow`, `neon`, `dock`) in name order when that folder has any, instead of its placeholder. Stations are listed in
`data/radio.json`. Then build as usual.

Only add music you may distribute (your own, or free-licensed), and add its credit to
[the third-party components](third_party.md). [Content packs](packs.md) cannot carry music.
