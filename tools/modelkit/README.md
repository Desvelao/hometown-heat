# Model kit

3D models built as code with Blender 5.2.6 in Docker, exported as `.glb`, checked against budgets
and rendered for review. Only Docker and make are needed.

```
make image                 # once
make new MODEL=chair       # copy of the example
make build MODEL=chair     # build, check, export
make review MODEL=chair    # build, then render the sheets (docs/review.md)
make test                  # the kit's own checks
```

A model is a folder in `models/`:

- `build.py`: `build(params, mesh, rig)` (it may import shared code from `models/_<name>.py`) fills an empty scene, facing -y and standing on z = 0 (Blender axes).
  `kit/mesh.py` has the shapes (each with a colour slot and a bone), `kit/rig.py` the skeleton and animations.
- `params.json`: the numbers worth tuning.
- `model.json`:

| Key | Meaning |
|---|---|
| `output` | `.glb` path from the project root (default: in the review folder) |
| `forward` | glTF axis the model faces: `-Z` (default, Godot), `+Z`, `+X`, `-X` |
| `slots` | `{name, preview}` per colour slot; vertex colour red holds `(slot + 0.5) / 8` |
| `budgets` | `max_triangles`, `max_bones`, `max_surfaces`, `height`, `width`, `depth` ([min, max]), `floor_tolerance`, `animations` |
| `review` | `turntable`, `animation_views`, `frames`, `once` (animations that do not loop), `target_camera` |

`target_camera`: `pitch_deg` (down from level), `distance` (m), `fov_deg` (vertical), `resolution`, `crop`
(pixels kept around the model), `zoom`, `animation` (whose first frame is shown).

Animations do not carry a loop flag in glTF: set it in the engine.

Project root: `../..` from here. Review renders: `build/models/<model>/` there.
