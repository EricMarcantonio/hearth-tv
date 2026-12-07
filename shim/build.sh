#!/usr/bin/env bash
# Build the TV's jellyfin-mpv-shim: the pinned upstream sdist + kiosk.patch,
# tested, as a wheel. scripts/build-in-container.sh runs this inside a
# debian:trixie container and installs the wheel into /opt/hearth-tv; the
# prepare and save commands are for a maintainer's own machine.
#
#   build.sh build     verify, patch, test, build; last line of output = wheel path
#   build.sh prepare   unpack + patch into work/ to edit the patch by hand
#   build.sh save      write kiosk.patch from work/ (diff against pristine)
#
# Upgrading: change UPSTREAM, run build; if a hunk rejects, prepare, fix the
# tree, save, build again.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
UPSTREAM_FILE=${SHIM_UPSTREAM_FILE:-$HERE/UPSTREAM}
PATCH_FILE=${SHIM_PATCH_FILE:-$HERE/kiosk.patch}
UPSTREAM_TESTS_FILE=${SHIM_UPSTREAM_TESTS_FILE:-$HERE/upstream-tests.txt}
CACHE=${SHIM_CACHE:-$HERE/cache}
# shellcheck source=/dev/null
. "$UPSTREAM_FILE"
NAME=jellyfin_mpv_shim-$VERSION
SDIST=$CACHE/$NAME.tar.gz

fetch() {
  mkdir -p "$CACHE"
  if [ ! -f "$SDIST" ]; then
    python3 -m pip download "jellyfin-mpv-shim==$VERSION" --no-deps --no-binary :all: \
      -d "$CACHE" -q >&2
  fi
  local got
  if command -v sha256sum >/dev/null; then
    got=$(sha256sum "$SDIST" | cut -d' ' -f1)
  else
    got=$(shasum -a 256 "$SDIST" | cut -d' ' -f1)
  fi
  if [ "$got" != "$SHA256" ]; then
    echo "build.sh: $SDIST has sha256 $got, UPSTREAM pins $SHA256" >&2
    exit 1
  fi
}

# unpack DIR: a pristine copy of the sdist under DIR/$NAME
unpack() { rm -rf "${1:?}/$NAME"; mkdir -p "$1"; tar -xzf "$SDIST" -C "$1"; }

# Portable flags: macOS ships BSD patch (-N forward, -t never ask).
apply_patch() {
  [ -s "$PATCH_FILE" ] || return 0
  patch -d "$1/$NAME" -p1 -N -t -s <"$PATCH_FILE" >&2 \
    || { echo "build.sh: $PATCH_FILE does not apply to $NAME" >&2; exit 1; }
  find "$1/$NAME" \( -name '*.orig' -o -name '*.rej' \) -delete
}

# The upstream modules that cover the files the patch edits, from
# upstream-tests.txt, run against the patched tree. Our own tests only see
# what we added; the patch inserts itself into upstream's login, player and
# user-store code, and "our own tests only" missed a kiosk view that no route
# reached (2026-10-05). Only modules that pass on a pristine sdist are listed;
# the header of that file says which ones cannot run without an mpv.
run_upstream_tests() {
  local dir=$1 py=$2 line mod mods=()
  while read -r line; do
    line=${line%%#*}
    mod=${line%% *}
    if [ -n "$mod" ]; then mods+=("$mod"); fi
  done <"$UPSTREAM_TESTS_FILE"
  if [ ${#mods[@]} -eq 0 ]; then
    echo "build.sh: $UPSTREAM_TESTS_FILE lists no upstream test modules" >&2
    exit 1
  fi
  echo "build.sh: ran ${#mods[@]} upstream test modules" >&2
  ( cd "$dir" && "$py" -m unittest "${mods[@]}" >&2 )
}

case "${1:-build}" in
  prepare)
    fetch; unpack "$HERE/work"; apply_patch "$HERE/work"
    echo "$HERE/work/$NAME" ;;
  save)
    fetch; P=$(mktemp -d); trap 'rm -rf "$P"' EXIT; unpack "$P"
    (cd "$HERE/work" && diff -ruN -x __pycache__ -x '*.egg-info' -x build -x '*.orig' -x '*.rej' \
        "$P/$NAME" "$NAME" \
      | sed -e "s#^--- $P/$NAME#--- a#" -e "s#^+++ $NAME#+++ b#" \
            -e "s#^diff -ruN .*#diff -ruN#") >"$PATCH_FILE" || true
    echo "$PATCH_FILE" ;;
  build)
    fetch; B=$(mktemp -d); trap 'rm -rf "$B"' EXIT; unpack "$B"; apply_patch "$B"
    python3 -m venv "$B/venv" >&2
    "$B/venv/bin/pip" install -q build "$B/$NAME" >&2
    ( cd "$B/$NAME" && "$B/venv/bin/python" -m unittest discover -s tests -p 'test_tv_kiosk*.py' >&2 )
    run_upstream_tests "$B/$NAME" "$B/venv/bin/python"
    mkdir -p "$HERE/dist"
    # Reproducible: the same sdist + patch gives a byte-identical wheel, so the
    # package only changes when the code really changed. A directory
    # with no commit yet makes git log print nothing and still succeed.
    EPOCH=$(git -C "$HERE" log -1 --format=%ct -- . 2>/dev/null || true)
    SOURCE_DATE_EPOCH=${EPOCH:-315532800} \
      "$B/venv/bin/python" -m build --wheel --outdir "$HERE/dist" "$B/$NAME" >&2
    ls -t "$HERE"/dist/*.whl | head -1 ;;
  *) echo "usage: build.sh build|prepare|save" >&2; exit 2 ;;
esac
