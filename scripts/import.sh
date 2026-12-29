#!/usr/bin/env bash
# Imports assets and builds Godot's class cache (.godot/). Needed once before tests or exports.
set -euo pipefail
cd "$(dirname "$0")/.."
# The first import of a fresh checkout can exit non-zero while it builds the cache; the next steps catch real errors.
godot --headless --import >/dev/null 2>&1 || true
