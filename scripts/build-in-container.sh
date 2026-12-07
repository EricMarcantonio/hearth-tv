#!/usr/bin/env bash
# Runs INSIDE a debian:trixie arm64 container (see build-deb.sh and the release
# workflow). Builds the patched shim into /opt/hearth-tv, so every shebang and
# pyvenv.cfg path is the one it has on the Pi, then packs the .deb into
# $OUT (default /src/dist). trixie matters: the venv holds compiled wheels for
# its Python 3.13, and the Pi runs the same.
set -euo pipefail
SRC=${SRC:-/src}
OUT=${OUT:-$SRC/dist}
PREFIX=/opt/hearth-tv
VERSION=$(tr -d '[:space:]' <"$SRC/VERSION")
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
# libmpv2: python-mpv loads it when the shim is imported. The rest is what
# build.sh and dpkg-deb need.
apt-get install -y -qq --no-install-recommends \
  ca-certificates python3 python3-venv python3-pip patch dpkg-dev libmpv2 gzip >/dev/null

# 1. The patched wheel, with the upstream tests run against the patched tree.
#    The tests have no repo checkout to hang off, so the cache lives in /tmp.
SHIM_CACHE=/tmp/shim-cache bash "$SRC/shim/build.sh" build | tee /tmp/build.out
WHEEL=$(tail -1 /tmp/build.out)

# 2. The venv at its final path, with the pinned dependency set.
rm -rf "$PREFIX"
python3 -m venv --system-site-packages "$PREFIX"
"$PREFIX/bin/pip" install -q -c "$SRC/shim/requirements.lock" "$WHEEL"
bash "$SRC/scripts/smoke.sh" "$PREFIX" "$SRC/shim/requirements.lock"

# 3. The package tree.
mkdir -p "$STAGE/opt" "$STAGE/DEBIAN"
cp -a "$PREFIX" "$STAGE/opt/hearth-tv"
cp -a "$SRC/src/." "$STAGE/"
# pip's own tooling is of no use on the TV and doubles the size.
rm -rf "$STAGE$PREFIX"/lib/python3*/site-packages/pip \
       "$STAGE$PREFIX"/lib/python3*/site-packages/pip-*.dist-info \
       "$STAGE$PREFIX/bin"/pip*
# The byte-code cache is made on the Pi by postinst (/opt is root-owned, so
# Python could not write it at run time), not shipped; and the venv's own
# .gitignore is no use there.
find "$STAGE" -type d -name __pycache__ -prune -exec rm -rf {} +
rm -f "$STAGE$PREFIX/.gitignore"
find "$STAGE" -type d -exec chmod 0755 {} +
find "$STAGE" -type f -perm /111 -exec chmod 0755 {} + -o -type f -exec chmod 0644 {} +
# Bundled shared libraries (pillow.libs) are not programs.
find "$STAGE$PREFIX" -type f -name '*.so.*' -exec chmod 0644 {} +

DOC=$STAGE/usr/share/doc/hearth-tv
mkdir -p "$DOC"
cp "$SRC/packaging/copyright" "$DOC/copyright"
printf 'hearth-tv (%s) trixie; urgency=medium\n\n  * Release %s. See https://github.com/EricMarcantonio/hearth-tv/releases\n\n -- Eric Marcantonio <noreply@users.noreply.github.com>  %s\n' \
  "$VERSION" "$VERSION" "$(date -R)" | gzip -9n >"$DOC/changelog.gz"
chmod 0644 "$DOC"/*

# lintian overrides, when any are justified.
if [ -f "$SRC/packaging/lintian-overrides" ]; then
  mkdir -p "$STAGE/usr/share/lintian/overrides"
  install -m 0644 "$SRC/packaging/lintian-overrides" "$STAGE/usr/share/lintian/overrides/hearth-tv"
fi

SIZE=$(du -sk --exclude=DEBIAN "$STAGE" | cut -f1)
sed -e "s/@VERSION@/$VERSION/" -e "s/@SIZE@/$SIZE/" "$SRC/packaging/control.in" >"$STAGE/DEBIAN/control"
install -m 0755 "$SRC/packaging/postinst" "$SRC/packaging/prerm" "$SRC/packaging/postrm" "$STAGE/DEBIAN/"
( cd "$STAGE" && find . -type f -not -path './DEBIAN/*' -printf '%P\0' | sort -z | xargs -0 md5sum >DEBIAN/md5sums )

mkdir -p "$OUT"
dpkg-deb --root-owner-group -Zxz --build "$STAGE" "$OUT/hearth-tv_${VERSION}_arm64.deb" >&2
echo "$OUT/hearth-tv_${VERSION}_arm64.deb"
