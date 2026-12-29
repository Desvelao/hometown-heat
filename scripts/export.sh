#!/usr/bin/env bash
# Exports one preset of export_presets.cfg after applying app.properties and the version.
# Usage: scripts/export.sh <preset name> <output file> [debug|release]
# Release Android presets need GODOT_ANDROID_KEYSTORE_RELEASE_{PATH,USER,PASSWORD}, from the environment
# or from keystore.env (git-ignored; see make keystore).
set -euo pipefail
cd "$(dirname "$0")/.."
preset=$1
out=$2
mode=${3:-debug}

if [ -f keystore.env ]; then set -a; . ./keystore.env; set +a; fi
if [ "$mode" = release ] && [[ "$preset" == Android* ]] && [ -z "${GODOT_ANDROID_KEYSTORE_RELEASE_PATH:-}" ]; then
    echo "Release signing is not configured: run 'make keystore' or set GODOT_ANDROID_KEYSTORE_RELEASE_PATH," >&2
    echo "GODOT_ANDROID_KEYSTORE_RELEASE_USER and GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD (see README)." >&2
    exit 2
fi

python3 scripts/app_props.py --apply
if [ -n "${APP_VERSION_NAME:-}${APP_VERSION_CODE:-}" ]; then
    # A version from the environment (dev builds: <version>-<stamp>) is for this export only: put the
    # normal one back in project.godot and export_presets.cfg afterwards, even if the export fails.
    trap 'env -u APP_VERSION_NAME -u APP_VERSION_CODE python3 scripts/app_props.py --apply >/dev/null' EXIT
fi
scripts/import.sh
mkdir -p "$(dirname "$out")"
rm -f "$out"
extra=()
# The AAB needs Gradle and the Android build template (android/, git-ignored, ~1 GB; first run downloads Gradle).
if [[ "$preset" == *AAB* ]]; then extra+=(--install-android-build-template); fi
godot --headless "--export-$mode" "$preset" "$out" "${extra[@]}"
rm -f "$out.idsig" # APK signature v4 sidecar, only used by adb incremental installs
if [ ! -s "$out" ]; then echo "export of '$preset' produced no $out" >&2; exit 1; fi
ls -l "$out"
