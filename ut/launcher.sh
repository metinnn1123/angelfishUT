#!/bin/sh
# SPDX-License-Identifier: LGPL-2.0-or-later
#
# Starts Angelfish with the system Qt 6 and the bundled KDE Frameworks.
# The confinement only allows shell builtins here (no dirname, uname, mkdir, ...).
cd "${0%/*}" || exit 1
APP=$PWD

PKG=${APP_ID%%_*}
[ -n "$PKG" ] || PKG=angelfishut.metin
# The app creates these on first write; only its own directories under $HOME are writable.
export XDG_DATA_HOME="$HOME/.local/share/$PKG"
export XDG_CONFIG_HOME="$HOME/.config/$PKG"
export XDG_CACHE_HOME="$HOME/.cache/$PKG"

export LD_LIBRARY_PATH="$APP/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export QT_PLUGIN_PATH="$APP/plugins${QT_PLUGIN_PATH:+:$QT_PLUGIN_PATH}"
export QML_IMPORT_PATH="$APP/qml${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"
export QML2_IMPORT_PATH="$QML_IMPORT_PATH"
export XDG_DATA_DIRS="$APP/share:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"

# The session already provides QT_QPA_PLATFORM (ubuntumirclient;wayland-egl;xcb) and the GL setup.
# Lomiri's Suru style is meant for the Lomiri toolkit; Kirigami looks right on a plain style.
export QT_QUICK_CONTROLS_STYLE=Basic

# The click confinement does not allow the Chromium sandbox.
export QTWEBENGINE_DISABLE_SANDBOX=1
export QTWEBENGINE_CHROMIUM_FLAGS="--no-sandbox ${QTWEBENGINE_CHROMIUM_FLAGS:-}"

exec "$APP/bin/angelfish" "$@"
