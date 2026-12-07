#!/usr/bin/env bash
# Run lintian on a .deb in a debian:trixie arm64 container. Warnings are
# shown; errors fail unless packaging/lintian-overrides justifies them.
# Usage: lintian.sh dist/hearth-tv_<version>_arm64.deb
set -euo pipefail
DEB=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
docker run --rm --platform linux/arm64 -v "$DEB":/hearth-tv.deb:ro debian:trixie bash -c '
  set -e
  apt-get update -qq
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends lintian >/dev/null
  lintian --fail-on error --tag-display-limit 0 --display-info /hearth-tv.deb
'
