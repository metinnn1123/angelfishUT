#!/bin/bash
# SPDX-License-Identifier: LGPL-2.0-or-later
#
# Builds the KDE Frameworks 6 pieces Angelfish needs (plus KirigamiAddons, QCoro and FutureSQL)
# against the system Qt 6 of the clickable 24.04-2.x image. Run by clickable inside the container
# (see clickable.yaml, library "kf6").
#
# Usage: build-kf6.sh <arch> <root> <install_dir>
#
# Everything is built into a persistent cache below <root>/build/kf6 because clickable wipes
# <install_dir> before each library build. Finished modules leave a stamp, so an interrupted
# build resumes. When cross compiling (arm64 on amd64) a native stage with kconfig_compiler is
# built first (KF6_HOST_TOOLING, see ut/toolchain-system-arm64.cmake).
set -euo pipefail

ARCH=$1
ROOT=$2
INSTALL_DIR=$3

KF_VERSION=6.28.0
QCORO_VERSION=0.13.0
FUTURESQL_VERSION=0.1.1
KIRIGAMI_ADDONS_VERSION=1.16.1
CORROSION_VERSION=0.6.1

JOBS=${JOBS:-$(nproc)}
CACHE=$ROOT/build/kf6
SRC=$CACHE/src
HOST_ARCH=amd64
[ "$(uname -m)" = aarch64 ] && HOST_ARCH=arm64
CROSS=0
[ "$ARCH" != "$HOST_ARCH" ] && CROSS=1

HOST_STAGE=$CACHE/stage-$HOST_ARCH-host
TARGET_STAGE=$CACHE/stage-$ARCH

mkdir -p "$SRC"

fetch_git() { # name url tag
    [ -d "$SRC/$1" ] || git clone --depth 1 -b "$3" "$2" "$SRC/$1"
}

fetch_kf() { # framework
    fetch_git "$1" "https://invent.kde.org/frameworks/$1.git" "v$KF_VERSION"
}

# Qt layout spelled out: USE_QT_SYS_PATHS would ask the *host* qmake when cross compiling.
KDE_DIRS=(-DKDE_INSTALL_LIBDIR=lib -DKDE_INSTALL_QMLDIR=qml -DKDE_INSTALL_QTPLUGINDIR=plugins
    -DKDE_INSTALL_PLUGINDIR=plugins -DKDE_INSTALL_QTMETATYPESDIR=metatypes)

# cmake_module <stage> <kind: host|target> <name> [extra cmake args...]
cmake_module() {
    local stage=$1 kind=$2 name=$3
    shift 3
    local stamp=$stage/.stamps/$name
    [ -e "$stamp" ] && return
    echo "=== [$kind] building $name ($(date +%T))"

    local build=$CACHE/build-$kind-$ARCH/$name
    [ "$kind" = host ] && build=$CACHE/build-host-$HOST_ARCH/$name
    rm -rf "$build"
    mkdir -p "$build" "$stage/.stamps"

    local args=(-G Ninja -S "$SRC/$name" -B "$build"
        -DCMAKE_BUILD_TYPE=Release
        -DCMAKE_INSTALL_PREFIX="$stage"
        -DCMAKE_PREFIX_PATH="$stage"
        -DBUILD_TESTING=OFF)

    # The clickable cross images export CC/CXX/... for the target architecture; the host stage
    # must be native or its tools can't run here.
    local run=()
    if [ "$kind" = host ]; then
        args+=(-DCMAKE_C_COMPILER=/usr/bin/gcc -DCMAKE_CXX_COMPILER=/usr/bin/g++)
        run=(env -u CC -u CXX -u CPP -u AR -u AS -u LD -u NM -u RANLIB -u STRIP -u OBJCOPY -u OBJDUMP
            -u READELF -u CFLAGS -u CXXFLAGS -u CPPFLAGS -u LDFLAGS -u PKG_CONFIG_PATH
            -u PKG_CONFIG_LIBDIR -u PKG_CONFIG_SYSROOT_DIR -u CMAKE_TOOLCHAIN_FILE)
    elif [ $CROSS = 1 ]; then
        args+=(-DCMAKE_TOOLCHAIN_FILE="$ROOT/ut/toolchain-system-$ARCH.cmake")
    fi

    "${run[@]}" cmake "${args[@]}" "$@"
    "${run[@]}" cmake --build "$build" --parallel "$JOBS"
    "${run[@]}" cmake --install "$build"
    touch "$stamp"
}

kf_module() { # stage kind framework [args...]
    local stage=$1 kind=$2 fw=$3
    shift 3
    fetch_kf "$fw"
    cmake_module "$stage" "$kind" "$fw" "${KDE_DIRS[@]}" -DBUILD_PYTHON_BINDINGS=OFF \
        -DWITH_X11=OFF -DWITH_WAYLAND=OFF -DKWINDOWSYSTEM_X11=OFF -DKWINDOWSYSTEM_WAYLAND=OFF "$@"
}

build_host_stack() {
    local s=$HOST_STAGE kind=host
    fetch_git extra-cmake-modules https://invent.kde.org/frameworks/extra-cmake-modules.git "v$KF_VERSION"
    cmake_module $s $kind extra-cmake-modules "${KDE_DIRS[@]}"
    # Only kconfig_compiler is needed from the host.
    kf_module $s $kind kconfig -DUSE_DBUS=OFF
}

build_stack() {
    local s=$TARGET_STAGE kind=target

    fetch_git extra-cmake-modules https://invent.kde.org/frameworks/extra-cmake-modules.git "v$KF_VERSION"
    cmake_module $s $kind extra-cmake-modules "${KDE_DIRS[@]}"

    for fw in kconfig kcoreaddons ki18n kdbusaddons kwindowsystem kcrash knotifications; do
        kf_module $s $kind $fw
    done
    # UBUNTU_TOUCH makes Kirigami use its mobile mode.
    kf_module $s $kind kirigami -DUBUNTU_TOUCH=ON -DDESKTOP_ENABLED=OFF

    # Needed by KirigamiAddons.
    for fw in kguiaddons kcolorscheme karchive kwidgetsaddons kglobalaccel; do
        kf_module $s $kind $fw
    done
    # Breeze icons are bundled separately (see assemble-kf6.sh).
    kf_module $s $kind kiconthemes -DUSE_BreezeIcons=OFF

    fetch_git kirigami-addons https://invent.kde.org/libraries/kirigami-addons.git "v$KIRIGAMI_ADDONS_VERSION"
    cmake_module $s $kind kirigami-addons "${KDE_DIRS[@]}"

    # Corrosion (builds the Rust ad blocker). Its helper runs during the build, so it is built natively
    # even when cross compiling, and installed next to the rest of the stage.
    fetch_git corrosion https://github.com/corrosion-rs/corrosion.git "v$CORROSION_VERSION"
    cmake_module $s host corrosion -DCORROSION_BUILD_TESTS=OFF

    fetch_git qcoro https://github.com/qcoro/qcoro.git "v$QCORO_VERSION"
    cmake_module $s $kind qcoro -DUSE_QT_VERSION=6 -DQCORO_BUILD_EXAMPLES=OFF -DQCORO_WITH_QTWEBSOCKETS=OFF

    fetch_git futuresql https://invent.kde.org/libraries/futuresql.git "v$FUTURESQL_VERSION"
    cmake_module $s $kind futuresql -DQT_MAJOR_VERSION=6 "${KDE_DIRS[@]}"
}

if [ $CROSS = 1 ]; then
    build_host_stack
fi
build_stack

echo "=== copying stage to $INSTALL_DIR"
mkdir -p "$INSTALL_DIR"
# Headers and cmake files stay: clickable puts $INSTALL_DIR in CMAKE_PREFIX_PATH for the app
# build. assemble-kf6.sh strips them when the click is assembled.
rsync -a --exclude '.stamps' "$TARGET_STAGE"/ "$INSTALL_DIR"/
echo "=== done"
