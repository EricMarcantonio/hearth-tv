#!/usr/bin/env bash
# This repo is public. Fail if anything that belongs to one household is in a
# tracked file: tailnet names, private addresses, domains, tokens.
# Usage: scripts/check-public.sh   (from anywhere; checks git-tracked files)
set -euo pipefail
cd "$(dirname "$0")/.."

# Patterns are extended regexes, matched case-insensitively.
patterns=(
  'tailfda13f'
  'marcantonio\.dev'
  '\.ts\.net'
  '(^|[^0-9.])10\.0\.[0-9]+\.[0-9]+'
  '(^|[^0-9.])192\.168\.[0-9]+\.[0-9]+'
  'home[-_ ]?assistant'
  'hass_token|ha_token|long[-_]lived'
  'living room pi'
  'pi-(downstairs-)?tv'
  'jarvis'
  'psk[=:]'
  'AccessToken"?: *"[A-Za-z0-9]{16,}'
  'ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|tskey-[A-Za-z0-9-]{10,}'
)
# SSID-looking values: a conf.json or tv.json key holding a network name.
patterns+=('"(ssid|wifi_ssid|wifi_password)" *: *"[^"]+"')

# This script names the patterns, so it is the one file that cannot be checked.
files=()
while IFS= read -r f; do files+=("$f"); done < <(git ls-files | grep -v -e '^scripts/check-public\.sh$' -e '^LICENSE$' -e '\.patch$')
status=0
for p in "${patterns[@]}"; do
  if hits=$(grep -nEIi -e "$p" -- "${files[@]}" 2>/dev/null); then
    echo "check-public: pattern '$p' matches:" >&2
    echo "$hits" >&2
    status=1
  fi
done
# The patch is checked on its added lines only, and for the household patterns.
if grep -nEi '^\+.*(tailfda13f|marcantonio\.dev|\.ts\.net|(^|[^0-9.])10\.0\.[0-9]+\.[0-9]+)' shim/kiosk.patch >&2; then
  status=1
fi
[ "$status" = 0 ] && echo "check-public: ok"
exit "$status"
