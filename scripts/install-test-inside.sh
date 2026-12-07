#!/usr/bin/env bash
# Inside a fresh debian:trixie container: apt installs /hearth-tv.deb with its
# dependencies, then the files, units and launcher are checked.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq /hearth-tv.deb >/dev/null

fail() { echo "install-test: $*" >&2; exit 1; }
for f in /usr/lib/hearth-tv/{jellyfin-tv-start,merge-conf,tv-hdmi-card,wifi-watchdog} \
         /opt/hearth-tv/bin/jellyfin-mpv-shim; do
  [ -x "$f" ] || fail "$f missing or not executable"
done
for f in /usr/share/hearth-tv/{conf.json,mpv.conf} \
         /usr/lib/systemd/system/{hearth-tv@.service,hearth-tv-wifi-watchdog.service,hearth-tv-wifi-watchdog.timer}; do
  [ -f "$f" ] || fail "$f missing"
done

# The shim runs from the installed venv.
/opt/hearth-tv/bin/jellyfin-mpv-shim --help >/dev/null
/opt/hearth-tv/bin/python3 -c "from jellyfin_mpv_shim.constants import KIOSK_PATCH; assert KIOSK_PATCH == 1"

# The units parse. systemd-analyze needs the binary; the units name no
# executable that is absent.
if command -v systemd-analyze >/dev/null; then
  systemd-analyze verify /usr/lib/systemd/system/hearth-tv-wifi-watchdog.service \
    /usr/lib/systemd/system/hearth-tv-wifi-watchdog.timer
fi

# The watchdog timer is enabled by the package, the TV instance is not.
[ -L /etc/systemd/system/timers.target.wants/hearth-tv-wifi-watchdog.timer ] \
  || fail "watchdog timer not enabled"
ls /etc/systemd/system/multi-user.target.wants/ 2>/dev/null | grep -q '^hearth-tv@' \
  && fail "hearth-tv@ must not be enabled by the package"

# The launcher: no household file means a clear failure.
useradd -m tvtest
if out=$(su tvtest -c '/usr/lib/hearth-tv/jellyfin-tv-start' 2>&1); then fail "start succeeded without /etc/hearth/tv.json"; fi
echo "$out" | grep -q '/etc/hearth/tv.json is missing' || fail "no clear message: $out"

# With one, the merged config lands in the user's home (cage is not started:
# true stands in for cage, which needs a display).
mkdir -p /etc/hearth
printf '{"kiosk_server": "https://jellyfin.example.com", "player_name": "Test TV"}\n' >/etc/hearth/tv.json
chmod 0644 /etc/hearth/tv.json
su tvtest -c 'export HEARTH_TV_CAGE=/bin/true; XDG_RUNTIME_DIR=/tmp/run-tvtest; mkdir -p $XDG_RUNTIME_DIR; export XDG_RUNTIME_DIR; /usr/lib/hearth-tv/jellyfin-tv-start'
C=/home/tvtest/.config/jellyfin-mpv-shim
grep -q '"kiosk_server": "https://jellyfin.example.com"' $C/conf.json || fail "kiosk_server not merged"
grep -q '"player_name": "Test TV"' $C/conf.json || fail "player_name not merged"
grep -q '/tmp/run-tvtest/jellyfin-mpv-shim.sock' $C/conf.json || fail "runtime dir not substituted"
grep -q "include=/tmp/run-tvtest/jellyfin-tv-audio.conf" $C/mpv.conf || fail "mpv.conf not rendered"
echo "install-test ok"
