#!/bin/bash
# SPDX-License-Identifier: LGPL-2.0-or-later
#
# Builds the Qt 6 / KDE Frameworks 6 stack that Angelfish needs, since Ubuntu
# Touch 24.04 only ships Qt 5.15. Run by clickable inside the noble container
# (see clickable.yaml, library "deps").
#
# Usage: build-deps.sh <arch> <root> <install_dir>
#   arch         amd64 or arm64 (clickable's ${ARCH})
#   root         project root (clickable's ${ROOT})
#   install_dir  where the finished stage is copied (the library's ${INSTALL_DIR})
#
# Everything is built into a persistent cache below <root>/build/deps because
# clickable wipes <install_dir> before every library build. Finished modules
# leave a stamp file, so an interrupted build resumes where it stopped.
# When cross compiling (arm64 on an amd64 host) a native "host" stack is built
# first and used as QT_HOST_PATH / KF6_HOST_TOOLING.
set -euo pipefail

ARCH=$1
ROOT=$2
INSTALL_DIR=$3

QT_VERSION=6.10.3
KF_VERSION=6.28.0
QCORO_VERSION=0.13.0
FUTURESQL_VERSION=0.1.1
KIRIGAMI_ADDONS_VERSION=1.16.1

JOBS=${JOBS:-$(nproc)}
CACHE=$ROOT/build/deps
SRC=$CACHE/src
HOST_ARCH=amd64
[ "$(uname -m)" = aarch64 ] && HOST_ARCH=arm64

declare -A TRIPLET=([amd64]=x86_64-linux-gnu [arm64]=aarch64-linux-gnu)
TARGET_TRIPLET=${TRIPLET[$ARCH]}
CROSS=0
[ "$ARCH" != "$HOST_ARCH" ] && CROSS=1

HOST_STAGE=$CACHE/stage-$HOST_ARCH-host
TARGET_STAGE=$CACHE/stage-$ARCH

mkdir -p "$SRC"

fetch_tarball() { # name url
    local dir=$SRC/$1
    if [ ! -d "$dir" ]; then
        mkdir -p "$SRC/tmp-$1"
        curl -fL --retry 3 "$2" | tar -xJ -C "$SRC/tmp-$1" --strip-components=1
        mv "$SRC/tmp-$1" "$dir"
    fi
}

fetch_git() { # name url tag
    local dir=$SRC/$1
    [ -d "$dir" ] || git clone --depth 1 -b "$3" "$2" "$dir"
}

fetch_qt() { # module
    fetch_tarball "$1" \
        "https://download.qt.io/official_releases/qt/${QT_VERSION%.*}/$QT_VERSION/submodules/$1-everywhere-src-$QT_VERSION.tar.xz"
}

fetch_kf() { # framework
    fetch_git "$1" "https://invent.kde.org/frameworks/$1.git" "v$KF_VERSION"
}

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

    local args=(-G Ninja -S "${CM_SRC:-$SRC/$name}" -B "$build"
        -DCMAKE_BUILD_TYPE=Release
        -DCMAKE_INSTALL_PREFIX="$stage"
        -DCMAKE_PREFIX_PATH="$stage"
        -DBUILD_TESTING=OFF)

    if [ "$kind" = target ] && [ $CROSS = 1 ]; then
        args+=(-DCMAKE_TOOLCHAIN_FILE="$ROOT/ut/toolchain-$ARCH.cmake"
            -DQT_HOST_PATH="$HOST_STAGE"
            -DQT_HOST_PATH_CMAKE_DIR="$HOST_STAGE/lib/cmake"
            -DKF6_HOST_TOOLING="$HOST_STAGE/lib/${TRIPLET[$HOST_ARCH]}/cmake")
    fi

    # The clickable cross images export CC/CXX/... for the target architecture. The host
    # stack must be native, otherwise its tools (syncqt, moc, ...) can't run here.
    local run=()
    if [ "$kind" = host ]; then
        args+=(-DCMAKE_C_COMPILER=/usr/bin/gcc -DCMAKE_CXX_COMPILER=/usr/bin/g++)
        run=(env -u CC -u CXX -u CPP -u AR -u AS -u LD -u NM -u RANLIB -u STRIP -u OBJCOPY -u OBJDUMP
            -u READELF -u CFLAGS -u CXXFLAGS -u CPPFLAGS -u LDFLAGS -u PKG_CONFIG_PATH
            -u PKG_CONFIG_LIBDIR -u PKG_CONFIG_SYSROOT_DIR -u CMAKE_TOOLCHAIN_FILE)
    fi

    "${run[@]}" cmake "${args[@]}" "$@"
    "${run[@]}" cmake --build "$build" --parallel "$JOBS"
    "${run[@]}" cmake --install "$build"
    touch "$stamp"
}

qt_module() { # stage kind module [args...]
    local stage=$1 kind=$2 mod=$3
    shift 3
    fetch_qt "$mod"
    cmake_module "$stage" "$kind" "$mod" -DQT_BUILD_EXAMPLES=OFF -DQT_BUILD_TESTS=OFF "$@"
}

# KDE install dirs. When cross compiling, USE_QT_SYS_PATHS would ask the *host* qmake and install
# the target's QML modules and plugins into the host stage, so spell the Qt layout out instead.
kde_dirs() { # kind
    if [ "$1" = target ]; then
        echo -DKDE_INSTALL_LIBDIR=lib -DKDE_INSTALL_QMLDIR=qml -DKDE_INSTALL_QTPLUGINDIR=plugins \
            -DKDE_INSTALL_PLUGINDIR=plugins -DKDE_INSTALL_QTMETATYPESDIR=metatypes
    else
        echo -DKDE_INSTALL_USE_QT_SYS_PATHS=ON
    fi
}

kf_module() { # stage kind framework [args...]
    local stage=$1 kind=$2 fw=$3
    shift 3
    fetch_kf "$fw"
    cmake_module "$stage" "$kind" "$fw" $(kde_dirs "$kind") -DBUILD_PYTHON_BINDINGS=OFF \
        -DWITH_X11=OFF -DWITH_WAYLAND=OFF -DKWINDOWSYSTEM_X11=OFF -DKWINDOWSYSTEM_WAYLAND=OFF "$@"
}

# Qt modules that only provide tools / things the host needs to compile the target.
build_host_stack() {
    local s=$HOST_STAGE kind=host
    # Only the build tools are needed, so skip everything that needs native -dev packages
    # (the container only has the target architecture's ones) and use Qt's bundled libraries.
    # DBus is the exception: the target build needs the host qdbuscpp2xml/qdbusxml2cpp tools.
    qt_module $s $kind qtbase -DFEATURE_xcb=OFF -DINPUT_opengl=no -DFEATURE_vulkan=OFF \
        -DFEATURE_dbus=ON -DFEATURE_openssl=OFF -DFEATURE_fontconfig=OFF -DFEATURE_xkbcommon=OFF \
        -DFEATURE_libinput=OFF -DFEATURE_glib=OFF -DFEATURE_cups=OFF -DFEATURE_system_freetype=OFF \
        -DFEATURE_system_harfbuzz=OFF -DFEATURE_system_png=OFF -DFEATURE_system_jpeg=OFF \
        -DFEATURE_system_zlib=OFF -DFEATURE_sql_sqlite=ON -DFEATURE_testlib=ON
    qt_module $s $kind qtshadertools
    qt_module $s $kind qtdeclarative
    qt_module $s $kind qttools -DFEATURE_assistant=OFF -DFEATURE_designer=OFF \
        -DFEATURE_qdoc=OFF -DFEATURE_distancefieldgenerator=OFF -DFEATURE_pixeltool=OFF \
        -DFEATURE_qtdiag=OFF -DFEATURE_qtplugininfo=OFF
    # QtWebEngine's cross build needs a native gn (searched in $QT_HOST_PATH/bin).
    fetch_qt qtwebengine
    CM_SRC=$SRC/qtwebengine/src/gn cmake_module $s $kind gn
    fetch_git extra-cmake-modules https://invent.kde.org/frameworks/extra-cmake-modules.git "v$KF_VERSION"
    cmake_module $s $kind extra-cmake-modules
    # Only kconfig_compiler is needed from the host; the host Qt has no DBus.
    kf_module $s $kind kconfig -DUSE_DBUS=OFF
}

build_stack() { # stage kind
    local s=$1 kind=$2

    # Lomiri/Mesa on the phones provides OpenGL ES.
    qt_module $s $kind qtbase -DFEATURE_xcb=OFF -DINPUT_opengl=es2 -DFEATURE_sql_sqlite=ON \
        -DFEATURE_testlib=ON -DFEATURE_system_sqlite=OFF -DFEATURE_dbus=ON -DFEATURE_openssl_linked=ON \
        -DFEATURE_vulkan=OFF
    qt_module $s $kind qtshadertools
    qt_module $s $kind qtdeclarative
    qt_module $s $kind qtsvg
    qt_module $s $kind qtimageformats
    qt_module $s $kind qt5compat
    qt_module $s $kind qttools -DFEATURE_assistant=OFF -DFEATURE_designer=OFF \
        -DFEATURE_qdoc=OFF -DFEATURE_distancefieldgenerator=OFF -DFEATURE_pixeltool=OFF \
        -DFEATURE_qtdiag=OFF -DFEATURE_qtplugininfo=OFF
    qt_module $s $kind qtwayland
    qt_module $s $kind qtwebchannel
    qt_module $s $kind qtpositioning
    # Chromium takes by far the longest (hours) and the most memory.
    qt_module $s $kind qtwebengine -DFEATURE_qtpdf_build=OFF -DFEATURE_qtwebengine_build=ON \
        -DFEATURE_webengine_proprietary_codecs=ON -DFEATURE_webengine_kerberos=OFF \
        -DFEATURE_webengine_spellchecker=OFF -DFEATURE_webengine_ozone_x11=OFF

    fetch_git extra-cmake-modules https://invent.kde.org/frameworks/extra-cmake-modules.git "v$KF_VERSION"
    cmake_module $s $kind extra-cmake-modules

    for fw in kconfig kcoreaddons ki18n kdbusaddons kwindowsystem kcrash knotifications; do
        kf_module $s $kind $fw
    done
    # Material/Basic QQC2 styles ship with qtdeclarative, so qqc2-desktop-style is skipped.
    # UBUNTU_TOUCH makes Kirigami use its mobile mode.
    kf_module $s $kind kirigami -DUBUNTU_TOUCH=ON -DDESKTOP_ENABLED=OFF

    # Needed by KirigamiAddons.
    for fw in kguiaddons kcolorscheme karchive kwidgetsaddons kglobalaccel; do
        kf_module $s $kind $fw
    done
    # Breeze icons are not bundled; icons come from Kirigami's own fallbacks / the app.
    kf_module $s $kind kiconthemes -DUSE_BreezeIcons=OFF

    fetch_git kirigami-addons https://invent.kde.org/libraries/kirigami-addons.git "v$KIRIGAMI_ADDONS_VERSION"
    cmake_module $s $kind kirigami-addons $(kde_dirs $kind)

    fetch_git qcoro https://github.com/qcoro/qcoro.git "v$QCORO_VERSION"
    cmake_module $s $kind qcoro -DUSE_QT_VERSION=6 -DQCORO_BUILD_EXAMPLES=OFF -DQCORO_WITH_QTWEBSOCKETS=OFF

    fetch_git futuresql https://invent.kde.org/libraries/futuresql.git "v$FUTURESQL_VERSION"
    cmake_module $s $kind futuresql -DQT_MAJOR_VERSION=6 $(kde_dirs $kind)
}

# Chromium also builds a host toolchain that links native nss/nspr. libnspr4-dev can't be
# co-installed for two architectures, so unpack the amd64 packages into a private prefix and
# point the host pkg-config at it (Qt's wrapper honours $PKG_CONFIG_HOST).
setup_host_sysroot() {
    local root=$CACHE/hostroot
    local triplet=${TRIPLET[$HOST_ARCH]}
    if [ ! -e "$root/.done" ]; then
        rm -rf "$root"
        mkdir -p "$root/debs"
        (cd "$root/debs" && apt-get download libnss3:$HOST_ARCH libnss3-dev:$HOST_ARCH \
            libnspr4:$HOST_ARCH libnspr4-dev:$HOST_ARCH)
        for deb in "$root"/debs/*.deb; do
            dpkg-deb -x "$deb" "$root"
        done
        # Make the .pc files point into the private prefix.
        find "$root" -name '*.pc' -exec sed -i "s|/usr\b|$root/usr|g" {} +
        cat > "$root/pkg-config-host" <<WRAP
#!/bin/sh
export PKG_CONFIG_PATH=$root/usr/lib/$triplet/pkgconfig:$root/usr/share/pkgconfig:/usr/lib/$triplet/pkgconfig:/usr/share/pkgconfig
exec /usr/bin/pkg-config "\$@"
WRAP
        chmod +x "$root/pkg-config-host"
        touch "$root/.done"
    fi
    export PKG_CONFIG_HOST=$root/pkg-config-host
    export LD_LIBRARY_PATH=$root/usr/lib/$triplet${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
}

if [ $CROSS = 1 ]; then
    setup_host_sysroot
    build_host_stack
fi
build_stack "$TARGET_STAGE" target

echo "=== copying stage to $INSTALL_DIR"
mkdir -p "$INSTALL_DIR"
# Headers and cmake files stay: clickable puts $INSTALL_DIR in CMAKE_PREFIX_PATH for the app
# build. They are stripped again when the click is assembled (see clickable.yaml).
rsync -a --exclude '.stamps' "$TARGET_STAGE"/ "$INSTALL_DIR"/
echo "=== done: $TARGET_TRIPLET"
