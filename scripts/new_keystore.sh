#!/usr/bin/env bash
# Creates release.keystore and keystore.env (both git-ignored). Back both up: an installed app can only be
# updated by a build signed with the same key.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ -e release.keystore ] || [ -e keystore.env ]; then
    echo "release.keystore or keystore.env already exists; refusing to overwrite a signing key." >&2
    exit 1
fi
# Letters and digits only: Godot passes the password to apksigner through a shell.
pw=$(head -c 48 /dev/urandom | base64 | tr -dc A-Za-z0-9 | head -c 24)
keytool -genkeypair -keystore release.keystore -alias release -keyalg RSA -keysize 4096 -validity 10000 \
    -dname "CN=Release" -storepass "$pw" -keypass "$pw"
umask 077
cat > keystore.env <<ENV
GODOT_ANDROID_KEYSTORE_RELEASE_PATH=/workspace/release.keystore
GODOT_ANDROID_KEYSTORE_RELEASE_USER=release
GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=$pw
ENV
chmod 600 keystore.env release.keystore
echo "Created release.keystore and keystore.env. Back them up somewhere private."
