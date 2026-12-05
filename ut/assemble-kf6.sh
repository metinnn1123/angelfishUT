#!/bin/bash
# SPDX-License-Identifier: LGPL-2.0-or-later
#
# Run by clickable after the app is built: merges the KF6 stack into the click tree.
# Qt itself comes from the system (framework ubuntu-touch-24.04-2.x).
# Usage: assemble-kf6.sh <root> <kf6_install_dir> <click_install_dir> <arch_triplet>
set -euo pipefail

ROOT=$1
DEPS=$2
CLICK=$3
TRIPLET=$4

rsync -a \
    --exclude='/bin' --exclude='/libexec' --exclude='/include' --exclude='/doc' \
    --exclude='/lib/cmake' --exclude='/lib/pkgconfig' --exclude='/metatypes' --exclude='/mkspecs' \
    --exclude='/share/doc' --exclude='/share/man' --exclude='/share/ECM' --exclude='*.a' --exclude='*.prl' \
    "$DEPS"/ "$CLICK"/

cp -r "$ROOT"/ut/qml/. "$CLICK"/qml/
mkdir -p "$CLICK"/share/icons
rsync -a --exclude='/mimetypes' --exclude='/applets' --exclude='/animations' \
    /usr/share/icons/breeze "$CLICK"/share/icons/

SYSLIB=/usr/lib/$TRIPLET
# ELF files whose dependencies have to be satisfied.
click_elfs() {
    find "$CLICK" -type f \( -name '*.so' -o -name '*.so.*' -o -path '*/bin/*' \) \
        -exec readelf -d {} + 2>/dev/null
}
needed_of() { # files... -> NEEDED sonames
    readelf -d "$@" 2>/dev/null | sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p' | sort -u
}

# What the device already has: everything the system Qt libraries pull in.
declare -A system
queue=()
for f in "$SYSLIB"/libQt6*.so.6; do queue+=("$f"); done
while [ ${#queue[@]} -gt 0 ]; do
    f=${queue[0]}; queue=("${queue[@]:1}")
    while read -r n; do
        [ -n "$n" ] || continue
        [ -z "${system[$n]:-}" ] || continue
        system[$n]=1
        [ -e "$SYSLIB/$n" ] && queue+=("$SYSLIB/$n")
    done < <(needed_of "$f")
done

# Libraries left to the device whatever happens (C library, GPU and input stack).
skip='^(libc\.so|libm\.so|libdl\.so|libpthread\.so|librt\.so|libutil\.so|libresolv\.so|ld-linux|libgcc_s|libstdc\+\+|libEGL|libGLESv2|libGL\.|libGLX|libOpenGL|libgbm|libdrm|libwayland|libudev|libinput|libmtdev|libxkbcommon|libQt6)'

libdir=$CLICK/lib
declare -A seen
changed=1
while [ $changed = 1 ]; do
    changed=0
    while read -r need; do
        [ -n "$need" ] || continue
        [[ $need =~ $skip ]] && continue
        [ -z "${system[$need]:-}" ] || continue
        [ -z "${seen[$need]:-}" ] || continue
        seen[$need]=1
        [ -z "$(find "$CLICK" -name "$need" -print -quit)" ] || continue
        src=$(find "$SYSLIB" /lib/"$TRIPLET" -maxdepth 1 -name "$need" 2>/dev/null | head -1)
        if [ -z "$src" ]; then
            echo "WARNING: $need not found in the build container"
            continue
        fi
        echo "bundling $need"
        cp -L "$src" "$libdir/$need"
        changed=1
    done < <(click_elfs | sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p' | sort -u)
done

STRIP=$(command -v "$TRIPLET-strip" || command -v strip)
find "$CLICK" -type f \( -name '*.so' -o -name '*.so.*' -o -name angelfish \) \
    -exec "$STRIP" --strip-unneeded {} + 2>/dev/null || true

du -sh "$CLICK"
