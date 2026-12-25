#!/usr/bin/env bash
# The only build entry point.  With `clean` or `--clean` it removes build/; it
# bootstraps deps/ninja when HOST_BUILD=OFF or no host ninja exists, then hands
# the whole build to CMake.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"

if [ "${1:-}" = "clean" ] || [ "${1:-}" = "--clean" ]; then
  rm -rf build
  shift
fi

# A Ninja executable supplied by NINJA-PATH, a host ninja with HOST_BUILD=ON,
# or fetched into deps/ninja otherwise must also be the CMake generator program.
deps_dir=deps
host_build=ON
ninja_release=ON
ninja_path=""
explicit_ninja_path=""
for arg in "$@"; do
  case "$arg" in
    -DLINEAGEOSTV_DEPS=*) deps_dir=${arg#*=} ;;
    -DHOST_BUILD=*) host_build=${arg#*=} ;;
    -DNINJA-PATH=*) explicit_ninja_path=${arg#*=} ;;
    -DNINJA-RELEASE=*) ninja_release=${arg#*=} ;;
  esac
done
case "$deps_dir" in
  /*) deps_dir_abs="$deps_dir" ;;
  *) deps_dir_abs="$PWD/$deps_dir" ;;
esac
bootstrap_ninja() {
  cmake \
    -DDIR="$deps_dir_abs/ninja" \
    -DOUTPUT="$deps_dir_abs/ninja/ninja" \
    -DRELEASE="$ninja_release" \
    -DURL=https://github.com/ninja-build/ninja/releases/download/v1.13.2/ninja-linux.zip \
    -DSHA256=5749cbc4e668273514150a80e387a957f933c6ed3f5f11e03fb30955e2bbead6 \
    -DGIT_URL=https://github.com/ninja-build/ninja.git \
    -DDEPS="$deps_dir_abs" \
    -P cmake/fetch_ninja.cmake
}
if [ -n "$explicit_ninja_path" ]; then
  ninja_path="$explicit_ninja_path"
elif [ "$host_build" = OFF ]; then
  ninja_path="$deps_dir_abs/ninja/ninja"
  if [ ! -x "$ninja_path" ] || ! "$ninja_path" --version >/dev/null 2>&1; then
    bootstrap_ninja
  fi
else
  if ! command -v ninja >/dev/null 2>&1; then
    ninja_path="$deps_dir_abs/ninja/ninja"
    if [ ! -x "$ninja_path" ] || ! "$ninja_path" --version >/dev/null 2>&1; then
      bootstrap_ninja
    fi
  fi
fi
cmake_args=(-S . -B build/cmake -G Ninja)
if [ -n "$ninja_path" ]; then
  cmake_args+=("-DCMAKE_MAKE_PROGRAM=$ninja_path")
fi
cmake "${cmake_args[@]}" "$@"

# A network sync is a step of every build while it is enabled.  The sync
# stamp would otherwise stay newer than its inputs and the stage would never
# run again after the first build.
if grep -q '^LINEAGEOSTV_SYNC_SOURCES:BOOL=ON$' build/cmake/CMakeCache.txt; then
  rm -f build/cmake/stamps/sources
fi

cmake --build build/cmake
