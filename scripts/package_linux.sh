#!/usr/bin/env bash
# Wraps an exported Linux binary into a .tar.gz, a .deb and an .rpm next to it (name, id and URL from app.properties).
# Usage: scripts/package_linux.sh <exported binary> <version>
set -euo pipefail
cd "$(dirname "$0")/.."
bin=$1
version=$2
prop() { python3 scripts/app_props.py --print "$1"; }
name=$(prop name)
id=$(prop id)
url=$(prop url)
slug=$(prop slug)
owner=$(basename "$(dirname "$url")")
maintainer="$owner <$owner@users.noreply.github.com>"
summary="Top-down open-world crime game played in real and invented cities"
# Package managers sort ~ before the release: 1.0.0~rc.1 < 1.0.0. A '-' would separate the package revision.
pkgver=${version/-/\~}
pkgver=${pkgver//-/.}
[ -f "$bin" ] || { echo "no Linux binary at $bin (export it first)" >&2; exit 1; }
out=$(cd "$(dirname "$bin")" && pwd)
base=$(basename "$bin" .x86_64)

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
umask 022
root=$work/root
install -Dm755 "$bin" "$root/usr/lib/$slug/$slug"
install -d "$root/usr/bin"
ln -s "../lib/$slug/$slug" "$root/usr/bin/$slug"
install -Dm644 icon.svg "$root/usr/share/icons/hicolor/scalable/apps/$id.svg"
install -Dm644 LICENSE "$root/usr/share/doc/$slug/copyright"
install -d "$root/usr/share/applications"
cat > "$root/usr/share/applications/$id.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=$name
Comment=$summary
Exec=$slug
Icon=$id
Categories=Game;ActionGame;
Terminal=false
StartupWMClass=$name
DESKTOP

# The archive keeps the executable bit and unpacks into one folder; no installation.
folder=$slug-$version
install -Dm755 "$bin" "$work/tar/$folder/$slug"
install -m644 LICENSE "$work/tar/$folder/LICENSE"
tar -C "$work/tar" --owner=0 --group=0 --numeric-owner -czf "$out/$base.tar.gz" "$folder"

# Godot loads its window, sound and graphics libraries at run time, so no tool can find them: listed by hand.
mkdir -p "$work/deb"
cp -a "$root/." "$work/deb/"
mkdir "$work/deb/DEBIAN"
cat > "$work/deb/DEBIAN/control" <<CONTROL
Package: $slug
Version: $pkgver
Architecture: amd64
Maintainer: $maintainer
Installed-Size: $(du -sk "$root" | cut -f1)
Depends: libc6, libgl1, libx11-6, libxcursor1, libxext6, libxi6, libxinerama1, libxrandr2, libxrender1, libfontconfig1
Recommends: libvulkan1, mesa-vulkan-drivers, libpulse0, libasound2 | libasound2t64, libxkbcommon0, libwayland-client0, libwayland-cursor0, libwayland-egl1, libdecor-0-0, libudev1, libdbus-1-3
Section: games
Priority: optional
Homepage: $url
Description: $summary
CONTROL
dpkg-deb --root-owner-group --build "$work/deb" "$out/$base.deb"

# Library names (not package names) work on Fedora and openSUSE alike. The binary carries the game's data after
# the executable: stripping it (rpmbuild's default) would delete the game.
requires=""
for lib in libGL.so.1 libX11.so.6 libXcursor.so.1 libXext.so.6 libXi.so.6 libXinerama.so.1 libXrandr.so.2 \
        libXrender.so.1 libfontconfig.so.1; do
    requires+="Requires: $lib()(64bit)"$'\n'
done
recommends=""
for lib in libvulkan.so.1 libpulse.so.0 libasound.so.2 libxkbcommon.so.0 libwayland-client.so.0 \
        libwayland-cursor.so.0 libwayland-egl.so.1 libudev.so.1 libdbus-1.so.3; do
    recommends+="Recommends: $lib()(64bit)"$'\n'
done
cat > "$work/game.spec" <<SPEC
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none
Name: $slug
Version: $pkgver
Release: 1
Summary: $summary
License: MIT
URL: $url
AutoReqProv: no
$requires$recommends
%description
$summary.

%install
cp -a "$root/." %{buildroot}/

%files
/usr/bin/$slug
/usr/lib/$slug
/usr/share/applications/$id.desktop
/usr/share/icons/hicolor/scalable/apps/$id.svg
/usr/share/doc/$slug
SPEC
rpmbuild -bb --target x86_64 --define "_topdir $work/rpm" "$work/game.spec" >"$work/rpm.log" 2>&1 \
    || { cat "$work/rpm.log" >&2; exit 1; }
cp "$work"/rpm/RPMS/x86_64/*.rpm "$out/$base.rpm"
ls -l "$out/$base.tar.gz" "$out/$base.deb" "$out/$base.rpm"
