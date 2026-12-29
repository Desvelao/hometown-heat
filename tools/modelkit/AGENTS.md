# AGENTS.md (model kit)

3D models as code; see `README.md` for commands and the `model.json` contract, `docs/review.md` for the loop.

- Docker only: every command goes through `make`. Never ask for Blender or Python packages on the host.
- Never edit an exported `.glb`: change the model's code or parameters and build again.
- Look at the review sheets before saying a model is done. `target.png` decides.
- Original content only: no downloaded or traced assets, no characters or brands of others.
- `kit/` knows nothing about any project; project specifics live in `models/<name>/`.
- Run `make test` after changing `kit/`.
