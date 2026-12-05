#!/bin/bash
# SPDX-License-Identifier: LGPL-2.0-or-later
#
# Run by clickable after the app is built: merges the Qt6/KF6 stack into the click tree.
# Usage: assemble-click.sh <root> <deps_install_dir> <click_install_dir> <arch_triplet>
set -euo pipefail

ROOT=$1
DEPS=$2
CLICK=$3
TRIPLET=$4

rsync -a \
    --include='/libexec/' --include='/libexec/QtWebEngineProcess' --exclude='/libexec/*' \
    --exclude='/bin' --exclude='/include' --exclude='/mkspecs' --exclude='/doc' \
    --exclude='/lib/cmake' --exclude='/lib/pkgconfig' --exclude='/lib/metatypes' \
    --exclude='/qml/Qt/test' --exclude='/qml/QtTest' --exclude='/share/doc' --exclude='/share/man' --exclude='*.a' --exclude='*.prl' \
    "$DEPS"/ "$CLICK"/

cp -r "$ROOT"/ut/qml/. "$CLICK"/qml/
cp "$ROOT"/ut/launcher-bundled.sh "$CLICK"/launcher.sh
chmod +x "$CLICK"/launcher.sh

# Bundle the system libraries that the stack links against but the device may lack (nss, cups,
# icu, ...), with their dependencies. libc, libstdc++ and the GPU/input stack are left to the device.
bundle_system_libs() {
    local libdir=$CLICK/lib/$TRIPLET
    local skip='^(libc\.so|libm\.so|libdl\.so|libpthread\.so|librt\.so|libutil\.so|libresolv\.so|ld-linux|libgcc_s|libstdc\+\+|libEGL|libGLESv2|libGL\.|libGLX|libOpenGL|libgbm|libdrm|libwayland|libudev|libinput|libmtdev|libxkbcommon)'
    declare -A seen
    mkdir -p "$libdir"
    local changed=1 need src
    while [ $changed = 1 ]; do
        changed=0
        while read -r need; do
            [ -n "$need" ] || continue
            [[ $need =~ $skip ]] && continue
            [ -z "${seen[$need]:-}" ] || continue
            seen[$need]=1
            [ -z "$(find "$CLICK" -name "$need" -print -quit)" ] || continue
            src=$(find "/usr/lib/$TRIPLET" "/lib/$TRIPLET" -maxdepth 1 -name "$need" 2>/dev/null | head -1)
            if [ -z "$src" ]; then
                echo "WARNING: $need not found in the build container"
                continue
            fi
            echo "bundling $need"
            cp -L "$src" "$libdir/$need"
            changed=1
        done < <(find "$CLICK" -type f \( -name '*.so' -o -name '*.so.*' -o -path '*/bin/*' -o -name QtWebEngineProcess \) \
                    -exec readelf -d {} + 2>/dev/null | sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p' | sort -u)
    done
}
bundle_system_libs

# Icon theme for Kirigami (Qt finds it through XDG_DATA_DIRS, see launcher.sh).
mkdir -p "$CLICK"/share/icons
rsync -a --exclude='/mimetypes' --exclude='/applets' --exclude='/animations' \
    /usr/share/icons/breeze "$CLICK"/share/icons/

STRIP=$(command -v "$TRIPLET-strip" || command -v strip)
find "$CLICK" -type f \( -name '*.so' -o -name '*.so.*' -o -name QtWebEngineProcess -o -name angelfish \) \
    -exec "$STRIP" --strip-unneeded {} + 2>/dev/null || true

du -sh "$CLICK"
