# Sound effects

Every sound in `data/sfx.json` is generated from its recipe (`core/audio/sfx.gd`). A file named after the sound's id
here (`audio/sfx/<id>.ogg` or `.wav`, e.g. `crash.ogg`, `siren.ogg`) replaces the generated one. Loops (`engine`,
`skid`, `siren`, `rotor`, `ring`) must be imported with looping on. Only add sounds you may use (original, or
free-licensed with its credit added to `docs/third_party.md`).
