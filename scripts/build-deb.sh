#!/usr/bin/env bash
# Build dist/hearth-tv_<version>_arm64.deb in a debian:trixie arm64 container.
# On an arm64 host this is native; elsewhere docker needs qemu/binfmt.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
docker run --rm --platform linux/arm64 \
  -v "$ROOT":/src -e SRC=/src -e OUT=/src/dist \
  debian:trixie bash /src/scripts/build-in-container.sh
