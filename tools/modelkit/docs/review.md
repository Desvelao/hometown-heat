# Review loop

The model is code, so an AI can improve it: edit, render, look, repeat.

1. Edit `models/<name>/build.py` or `params.json`.
2. `make review MODEL=<name>`. A broken budget stops here (`report.json` lists why).
3. Open every sheet in the review folder and go through the checklist below, writing down findings before
   fixing anything. Judge only what is in the pictures, not what the code intends.
4. Fix the findings, render again, and compare with the previous sheets (keep a copy).
5. Stop when the checklist passes. Show the sheets to a person: the last word is theirs.

For an unbiased pass, give a fresh agent only the sheets, this checklist and one line saying what the model is.

## Sheets

- `turntable.png`: the rest pose from several sides.
- `animations.png`: frames of each animation, one row per view.
- `target.png`: the model as the game's camera sees it, at real pixel size and enlarged. **This one decides**:
  detail that does not show here is not worth its triangles.

## Checklist

- [ ] It reads as what it should be at real size, from the silhouette alone.
- [ ] Its facing is obvious (front, side and back differ at real size).
- [ ] Parts are attached: no floating pieces, no gaps at joints in any frame.
- [ ] No part passes through another in a way you can see.
- [ ] Nothing sinks under the floor or floats above it.
- [ ] Each animation is recognisable from its frames and differs from the others; loops join up.
- [ ] Proportions and colours match the project's art style (compare with a screenshot of it).

A renderer's look is not the game's: check shaders and outlines in the engine before calling a model done.
