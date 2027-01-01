#!/usr/bin/env bash
# Builds distributable Linux packages from the Flutter release bundle:
#   dist/opensora-linux-x64.tar.gz
#   dist/opensora_<version>_amd64.deb
#   dist/opensora-<version>-1.x86_64.rpm
#
# Requires: tar, dpkg-deb, rpmbuild (install the "rpm" package on Debian/Ubuntu).
# Usage: bash tool/package_linux.sh [path/to/bundle]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

VERSION="$(awk '/^version:/ {print $2}' pubspec.yaml | cut -d+ -f1)"
VERSION="${VERSION:-0.1.3}"
BUNDLE="${1:-$ROOT/build/linux/x64/release/bundle}"

if [ ! -x "$BUNDLE/opensora" ]; then
  echo "Linux bundle bulunamadı: $BUNDLE" >&2
  echo "Önce 'flutter build linux --release' çalıştır." >&2
  exit 1
fi
command -v dpkg-deb >/dev/null 2>&1 || { echo "dpkg-deb bulunamadı." >&2; exit 1; }

DIST="$ROOT/dist"
rm -rf "$DIST"
mkdir -p "$DIST"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# --- Portable tar.gz ---------------------------------------------------------
tar -C "$(dirname "$BUNDLE")" -czf "$DIST/opensora-linux-x64.tar.gz" "$(basename "$BUNDLE")"

# --- Debian package (.deb) ---------------------------------------------------
DEBROOT="$WORK/deb/opensora_${VERSION}_amd64"
mkdir -p \
  "$DEBROOT/DEBIAN" \
  "$DEBROOT/opt/opensora" \
  "$DEBROOT/usr/bin" \
  "$DEBROOT/usr/share/applications" \
  "$DEBROOT/usr/share/icons/hicolor/512x512/apps" \
  "$DEBROOT/usr/share/doc/opensora"
cp -a "$BUNDLE/." "$DEBROOT/opt/opensora/"
rm -rf "$DEBROOT/opt/opensora/lib/"*.debug 2>/dev/null || true
install -m 0755 "$ROOT/packaging/opensora-launcher.sh" "$DEBROOT/usr/bin/opensora"
install -m 0644 "$ROOT/packaging/opensora.desktop" "$DEBROOT/usr/share/applications/opensora.desktop"
install -m 0644 "$ROOT/packaging/opensora.png" "$DEBROOT/usr/share/icons/hicolor/512x512/apps/opensora.png"
install -m 0644 "$ROOT/LICENSE" "$DEBROOT/usr/share/doc/opensora/LICENSE"
install -m 0644 "$ROOT/packaging/copyright" "$DEBROOT/usr/share/doc/opensora/copyright"

SIZE_KB="$(du -sk "$DEBROOT" | cut -f1)"
cat > "$DEBROOT/DEBIAN/control" <<EOF
Package: opensora
Version: $VERSION
Section: sound
Priority: optional
Architecture: amd64
Installed-Size: $SIZE_KB
Maintainer: kerem5528071280 <kerem5528071280@users.noreply.github.com>
Homepage: https://github.com/kerem5528071280/open-sora
Depends: libgtk-3-0 | libgtk-3-0t64, libblkid1, liblzma5, libmpv2 | libmpv1, libepoxy0, libwayland-client0, libwayland-egl1, libfontconfig1, libstdc++6, libgcc-s1, libc6 (>= 2.34)
Recommends: mpv
Description: OpenSora — reklamsız, açık kaynaklı YouTube Music alternatifi
 OpenSora, Android, Linux ve Windows için Flutter ile geliştirilmiş reklamsız
 bir YouTube Music alternatifidir. Canlı kelime/hece senkronlu şarkı sözleri,
 çevrimdışı indirme, kitaplık, çalma listeleri ve Spotify / YouTube Music
 listesi içe aktarma özelliklerini içerir.
EOF
dpkg-deb --root-owner-group --build "$DEBROOT" "$DIST/opensora_${VERSION}_amd64.deb" >/dev/null

# --- RPM package (.rpm) ------------------------------------------------------
if command -v rpmbuild >/dev/null 2>&1; then
  mkdir -p "$WORK/rpmbuild"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
  cat > "$WORK/opensora.spec" <<'SPEC'
%global debug_package %{nil}
%global _build_id_links none
%define __os_install_post %{nil}
Name:           opensora
Version:        @VERSION@
Release:        1
Summary:        Reklamsız, açık kaynaklı YouTube Music alternatifi
License:        GPL-3.0-or-later
URL:            https://github.com/kerem5528071280/open-sora
BuildArch:      x86_64
AutoReqProv:    no
Requires:       gtk3, libepoxy, libwayland-client, libwayland-egl, fontconfig, libblkid, xz-libs, glibc, libstdc++, (mpv-libs or libmpv2)
%description
OpenSora, Android, Linux ve Windows için Flutter ile geliştirilmiş reklamsız bir
YouTube Music alternatifidir. Canlı kelime/hece senkronlu şarkı sözleri,
çevrimdışı indirme, kitaplık, çalma listeleri ve Spotify / YouTube Music listesi
içe aktarma özelliklerini içerir.
%install
rm -rf %{buildroot}
mkdir -p %{buildroot}/opt/opensora
cp -a "%{opensora_bundle}/." %{buildroot}/opt/opensora/
install -d %{buildroot}/usr/bin
install -d %{buildroot}/usr/share/applications
install -d %{buildroot}/usr/share/icons/hicolor/512x512/apps
install -d %{buildroot}/usr/share/licenses/opensora
install -d %{buildroot}/usr/share/doc/opensora
install -m 0755 "%{launcher}" %{buildroot}/usr/bin/opensora
install -m 0644 "%{desktop}" %{buildroot}/usr/share/applications/opensora.desktop
install -m 0644 "%{icon}" %{buildroot}/usr/share/icons/hicolor/512x512/apps/opensora.png
install -m 0644 "%{license_file}" %{buildroot}/usr/share/licenses/opensora/LICENSE
install -m 0644 "%{copyright_file}" %{buildroot}/usr/share/doc/opensora/copyright
%files
/opt/opensora
/usr/bin/opensora
/usr/share/applications/opensora.desktop
/usr/share/icons/hicolor/512x512/apps/opensora.png
/usr/share/licenses/opensora/LICENSE
/usr/share/doc/opensora/copyright
SPEC
  sed -i "s/@VERSION@/$VERSION/" "$WORK/opensora.spec"
  rpmbuild -bb \
    --define "_topdir $WORK/rpmbuild" \
    --define "opensora_bundle $BUNDLE" \
    --define "launcher $ROOT/packaging/opensora-launcher.sh" \
    --define "desktop $ROOT/packaging/opensora.desktop" \
    --define "icon $ROOT/packaging/opensora.png" \
    --define "license_file $ROOT/LICENSE" \
    --define "copyright_file $ROOT/packaging/copyright" \
    "$WORK/opensora.spec" >/dev/null
  cp "$WORK/rpmbuild/RPMS/x86_64/opensora-${VERSION}-1.x86_64.rpm" "$DIST/"
else
  echo "UYARI: rpmbuild bulunamadı; RPM paketi atlandı." >&2
fi

# --- AppImage ----------------------------------------------------------------
APPIMAGETOOL="${APPIMAGETOOL:-}"
if [ -z "$APPIMAGETOOL" ]; then
  if command -v appimagetool >/dev/null 2>&1; then
    APPIMAGETOOL="$(command -v appimagetool)"
  else
    TOOL_CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/opensora-tools"
    mkdir -p "$TOOL_CACHE"
    APPIMAGETOOL="$TOOL_CACHE/appimagetool-x86_64.AppImage"
    if [ ! -x "$APPIMAGETOOL" ] && command -v curl >/dev/null 2>&1; then
      curl -fsSL --retry 3 --max-time 180 -o "$APPIMAGETOOL" \
        "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage" || rm -f "$APPIMAGETOOL"
      chmod +x "$APPIMAGETOOL" 2>/dev/null || true
    fi
  fi
fi

if [ -n "$APPIMAGETOOL" ] && [ -x "$APPIMAGETOOL" ]; then
  APPDIR="$WORK/OpenSora.AppDir"
  mkdir -p \
    "$APPDIR/opt/opensora" \
    "$APPDIR/usr/bin" \
    "$APPDIR/usr/share/applications" \
    "$APPDIR/usr/share/icons/hicolor/512x512/apps"
  cp -a "$BUNDLE/." "$APPDIR/opt/opensora/"
  cat > "$APPDIR/AppRun" <<'APPRUN'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"
export APPDIR="${APPDIR:-$HERE}"
exec "$APPDIR/opt/opensora/opensora" "$@"
APPRUN
  chmod +x "$APPDIR/AppRun"
  cat > "$APPDIR/usr/bin/opensora" <<'APPLAUNCHER'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"
exec "$HERE/../../opt/opensora/opensora" "$@"
APPLAUNCHER
  chmod +x "$APPDIR/usr/bin/opensora"
  cp "$ROOT/packaging/opensora-appimage.desktop" "$APPDIR/opensora.desktop"
  cp "$ROOT/packaging/opensora.png" "$APPDIR/opensora.png"
  install -m 0644 "$ROOT/packaging/opensora-appimage.desktop" "$APPDIR/usr/share/applications/opensora.desktop"
  install -m 0644 "$ROOT/packaging/opensora.png" "$APPDIR/usr/share/icons/hicolor/512x512/apps/opensora.png"
  RUNTIME_ARGS=()
  if [ -f "$ROOT/packaging/runtime-x86_64" ]; then
    RUNTIME_ARGS+=(--runtime-file "$ROOT/packaging/runtime-x86_64")
  fi
  ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 "$APPIMAGETOOL" --no-appstream "${RUNTIME_ARGS[@]}" \
    "$APPDIR" "$DIST/opensora-${VERSION}-x86_64.AppImage" >/dev/null
else
  echo "UYARI: appimagetool bulunamadı; AppImage paketi atlandı." >&2
fi

echo "Paketler hazır:"
ls -lh "$DIST"
