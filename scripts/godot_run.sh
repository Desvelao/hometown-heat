#!/usr/bin/env bash
# Runs a SceneTree script headless (tests/run_tests.gd, tests/smoke.gd, ...). Fails on a non-zero exit
# or on any script error in the output, since Godot keeps running after most of them.
# Usage: scripts/godot_run.sh <script.gd> [extra godot args]
set -uo pipefail
cd "$(dirname "$0")/.."
[ -d .godot ] || scripts/import.sh
log=$(mktemp)
godot --headless --script "$@" 2>&1 | tee "$log"
rc=${PIPESTATUS[0]}
if grep -qE "SCRIPT ERROR|Parse Error|Failed to load script" "$log"; then
    echo "!! script errors in $1" >&2
    rc=1
fi
rm -f "$log"
exit "$rc"
