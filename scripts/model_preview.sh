#!/usr/bin/env bash
# Runs scripts/model_preview.gd on a virtual display (inside the container). A script of its own so that
# xvfb-run is not the container's first process, where it would wait for Xvfb's signal for ever.
# Arguments go to Godot (e.g. --rendering-method gl_compatibility).
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/import.sh
xvfb-run -a godot --path /workspace "$@" --script scripts/model_preview.gd
