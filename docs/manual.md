# Player manual

A top-down open-world crime game in a comic style. You drive and walk around a city, take missions and jobs, and
stay ahead of the police. It plays offline, on Android, Linux and Windows.

![The title screen](images/title.png)

## Requirements

| Platform | Needs |
|---|---|
| Android | Android 7.0 or later, on a 64-bit or 32-bit ARM device, with Vulkan or OpenGL ES 3.0 |
| Linux, Windows | A 64-bit (x86_64) computer with a graphics card that supports Vulkan |

## Installing

Download the file for your device from the project's **Releases** page.

- **Android** (`.apk`): open it on the phone and allow your browser or file manager to install apps.
- **Debian, Ubuntu** (`-linux.deb`) and **Fedora, openSUSE** (`-linux.rpm`): open the file with your software
  installer; the game then appears in the applications menu.
- **Other Linux** (`-linux.tar.gz`): unpack it and open the game inside the folder. (`-linux.x86_64` is the same
  game on its own: run `chmod +x` on the file, then open it.)
- **Windows** (`-windows.exe`): run it. It is not signed, so Windows may warn you: **More info**, **Run anyway**.

A newer version installs over the previous one and keeps your saves.

## First steps

1. Answer **who is playing?** For a younger player you also choose a parent PIN (see below).
2. Press **PLAY**. You start in a car. Short hints show the controls the first time you need them.
3. Open the **phone**, choose **MAPS** and mark a spot: the map draws the way there.
4. To get a first job done, open the phone's **JOBS** app, pick one and follow it.

In Port Bruma, Nora at the Bar El Faro and Old Teo on the El Molino farm have work for you.

## Controls

| Action | Keyboard | Gamepad | Touch |
|---|---|---|---|
| Accelerate / brake | W / S, arrows | A or RT / X or LT | GAS / BRAKE |
| Steer, walk | A / D, W A S D, arrows | left stick | joystick |
| Run, drift | Space | B or RB | RUN / DRIFT |
| Get in or out, talk | F or Enter | Y | ENTER / EXIT |
| Punch or shoot | Ctrl or K | X | FIRE |
| Next weapon | Q | LB | WEAPON |
| Horn, start a vehicle job | H | LB | |
| Siren | V | L3 | SIREN |
| Radio | T | D-pad down | RADIO |
| Phone | P | Right stick click | PHONE |
| Back to the start point | R | Back | |
| Pause | Esc | Start | II, or Android back |

Change keys and gamepad buttons in **SETTINGS > CONTROLS**.

## Playing

![The city map with a marked route](images/map.png)

Drive or walk around, take missions from people and ringing payphones, do side jobs and vehicle jobs, and spend
what you earn on weapons, cars, safehouses, clothes and remote-control toys. Crimes bring the police.

The [gameplay guide](gameplay.md) explains all of it, including the toy controls. Extra cities and missions come in
[content packs](packs.md): the title screen's **PACKS** shows where to copy them. The car radio can play
[your own music](radio.md).

## Saving

Money, respect and finished missions are saved as you go. To also keep your position, the time, your weapons and
your garage, use **SAVE GAME** at a safehouse.

Saves stay on your device. **Uninstalling the game, or clearing its data, deletes them.** On Linux they are in
`~/.local/share/godot/app_userdata/<game name>/`, on Windows in `%APPDATA%\Godot\app_userdata\<game name>\`; copy
that folder to back them up.

## Settings

**SETTINGS** is on the title screen and in the pause menu: language (English, Spanish), sound, graphics, gameplay,
touch controls (size, hand, tilt steering), controls and accessibility (text size, subtitles for sounds, hold or
toggle, aim assist, hints).

## Player age and parent PIN

Choosing a younger age (little, junior, teen) makes the game gentler: weapons, fighting, police, crashes and
missions change (see [for parents](parents.md)). A 4-digit parent PIN is needed to make it more mature again. There is **no recovery** of a
forgotten PIN: clear the app's data on Android, or delete `settings.json` in the folder above on a computer.
Clearing the data also deletes your saves.

## Problems

| Problem | Try |
|---|---|
| The game runs slowly | SETTINGS > GRAPHICS: low quality, few vehicles, night lights off |
| You are stuck | Press R, or use the phone's **STUCK** app |
| A content pack does not show | Open PACKS, press RESCAN and read why it did not load |
| Android refuses to install an update | The installed copy is a development build: uninstall it (this deletes its saves) |
| MY MUSIC is silent | Check the audio permission and the folder: see [your own music](radio.md) |

To report a bug, open an issue on the project's repository and include the version shown in the corner of the
title screen, your device, and what you did. Report security problems privately (the repository's **Security**
tab).

## Privacy

The game has no accounts, adverts, analytics or crash reports, and on Android it has no permission to use the
internet. It collects nothing about you and sends nothing anywhere. Settings (including the parent PIN, as plain
text) and saves stay on your device. The only permission it asks for is to read your audio files, for MY MUSIC.
