#!/usr/bin/env bash
# Smoke check of a built shim virtualenv: the patched package imports, and the
# installed versions are the pinned ones. Usage: smoke.sh [VENV] [LOCKFILE]
set -euo pipefail
HERE=$(cd "$(dirname "$0")/.." && pwd)
VENV=${1:-/opt/hearth-tv}
LOCK=${2:-$HERE/shim/requirements.lock}

"$VENV/bin/python3" -c \
  "from jellyfin_mpv_shim.constants import KIOSK_PATCH; from jellyfin_mpv_shim import kiosk_runtime; assert KIOSK_PATCH == 1"

# The versions that actually resolved are the pinned ones. Not `pip check`:
# this venv is --system-site-packages, so pip check also reports the distro's
# own stub packages, which have nothing to do with the TV.
"$VENV/bin/python3" - "$LOCK" <<'PY'
import sys
from importlib.metadata import PackageNotFoundError, version

want = {}
for line in open(sys.argv[1], encoding="utf-8"):
    line = line.split("#")[0].strip()
    if line:
        name, _, ver = line.partition("==")
        want[name.lower()] = ver
bad = []
for name, ver in want.items():
    try:
        got = version(name)
    except PackageNotFoundError:
        bad.append("%s: not installed" % name)
    else:
        if got != ver:
            bad.append("%s: %s, pinned %s" % (name, got, ver))
if bad:
    sys.exit("; ".join(bad))
print("pinned versions ok: %d packages" % len(want))
PY

# The entry point exists and starts far enough to print its usage.
test -x "$VENV/bin/jellyfin-mpv-shim"
"$VENV/bin/jellyfin-mpv-shim" --help >/dev/null
echo "smoke ok"
