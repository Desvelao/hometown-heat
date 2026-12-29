#!/usr/bin/env bash
# Runs scripts/screenshots.gd on a virtual display (inside the container): the screenshots in docs/images/.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/import.sh
xvfb-run -a -s "-screen 0 1280x720x24" godot --path /workspace --resolution 1280x720 --audio-driver Dummy \
    --script scripts/screenshots.gd -- --packs-dir=/tmp/no-packs
