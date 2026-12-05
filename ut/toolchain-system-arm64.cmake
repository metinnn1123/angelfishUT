# SPDX-License-Identifier: LGPL-2.0-or-later
#
# Cross compiling for arm64 against the system Qt 6 of the clickable 24.04-2.x image
# (qt6-*-dev:arm64 for the target, the amd64 packages provide moc, rcc, qmlcachegen, ...).
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(CMAKE_C_COMPILER aarch64-linux-gnu-gcc)
set(CMAKE_CXX_COMPILER aarch64-linux-gnu-g++)
set(CMAKE_LIBRARY_ARCHITECTURE aarch64-linux-gnu)

get_filename_component(_ut_root "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)
set(QT_HOST_PATH "/usr" CACHE PATH "")
set(QT_HOST_PATH_CMAKE_DIR "/usr/lib/x86_64-linux-gnu/cmake" CACHE PATH "")
# Native kconfig_compiler built by build-kf6.sh.
set(KF6_HOST_TOOLING "${_ut_root}/build/kf6/stage-amd64-host/lib/cmake" CACHE PATH "")

set(ENV{PKG_CONFIG_LIBDIR} "/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/lib/pkgconfig:/usr/share/pkgconfig")
set(ENV{PKG_CONFIG_PATH} "")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY BOTH)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE BOTH)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE BOTH)
