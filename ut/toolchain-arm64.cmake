# SPDX-License-Identifier: LGPL-2.0-or-later
#
# Cross compiling for arm64 from an amd64 noble container (clickable --arch arm64).
# The native "host" stack built by build-deps.sh provides the tools that have to run
# during the build (moc, rcc, qmlcachegen, kconfig_compiler, ...).
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(CMAKE_C_COMPILER aarch64-linux-gnu-gcc)
set(CMAKE_CXX_COMPILER aarch64-linux-gnu-g++)
set(CMAKE_LIBRARY_ARCHITECTURE aarch64-linux-gnu)

get_filename_component(_ut_root "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)
set(_host_stage "${_ut_root}/build/deps/stage-amd64-host")
set(QT_HOST_PATH "${_host_stage}" CACHE PATH "")
set(QT_HOST_PATH_CMAKE_DIR "${_host_stage}/lib/cmake" CACHE PATH "")
# KDE installs into the Debian multiarch libdir.
set(KF6_HOST_TOOLING "${_host_stage}/lib/x86_64-linux-gnu/cmake" CACHE PATH "")

# Multiarch: arm64 libraries live in /usr/lib/aarch64-linux-gnu, headers in /usr/include.
set(ENV{PKG_CONFIG_LIBDIR} "/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/lib/pkgconfig:/usr/share/pkgconfig")
set(ENV{PKG_CONFIG_PATH} "")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY BOTH)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE BOTH)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE BOTH)
