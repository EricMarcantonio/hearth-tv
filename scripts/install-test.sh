#!/usr/bin/env bash
# Install a built .deb into a fresh trixie container and check what it shipped.
# Usage: install-test.sh dist/hearth-tv_<version>_arm64.deb  (run on the host)
set -euo pipefail
DEB=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
ROOT=$(cd "$(dirname "$0")/.." && pwd)
docker run --rm --platform linux/arm64 -v "$DEB":/hearth-tv.deb:ro -v "$ROOT/scripts":/scripts:ro \
  debian:trixie bash /scripts/install-test-inside.sh
