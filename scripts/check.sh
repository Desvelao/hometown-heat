#!/usr/bin/env bash
# The standard check: app.properties applied, every GDScript parses, unit tests and smoke test pass.
set -uo pipefail
cd "$(dirname "$0")/.."
rc=0

echo "== app.properties"
python3 scripts/app_props.py --check || rc=1

echo "== import"
scripts/import.sh

echo "== parse-check"
while IFS= read -r f; do
    out=$(godot --headless --check-only --script "$f" 2>&1 | grep -E "SCRIPT ERROR|Parse Error" -A2)
    if [ -n "$out" ]; then echo "-- $f"; echo "$out"; rc=1; fi
done < <(find . -name '*.gd' -not -path './.godot/*' -not -path './android/*' -not -path './tools/*' -not -path './addons/*' | sort)

echo "== unit tests"
scripts/godot_run.sh tests/run_tests.gd || rc=1

echo "== smoke test"
scripts/godot_run.sh tests/smoke.gd || rc=1

# Scene-level tests (play the real scenes headless): one SceneTree script per file.
for t in tests/integration/*.gd; do
    [ -e "$t" ] || continue
    echo "== $t"
    scripts/godot_run.sh "$t" || rc=1
done

if [ "$rc" -eq 0 ]; then echo "check: OK"; else echo "check: FAILED" >&2; fi
exit "$rc"
