#!/usr/bin/env bash
# Drives wifi-watchdog through its failure paths with fake network commands.
# Needs GNU coreutils, so it runs on Linux: directly, or on a Mac with
#   docker run --rm -v "$PWD:/r:ro" debian:trixie-slim bash -c \
#     'apt-get update -qq && apt-get install -yqq python3 gawk >/dev/null && /r/scripts/watchdog-test.sh'
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
WD=$PWD/src/usr/lib/hearth-tv/wifi-watchdog
failed=0
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

# Each fake reads what the network looks like from $FAKE and records what it
# was asked to do in $FAKE/calls.
mkdir -p "$T/bin"
fake() { cat > "$T/bin/$1"; chmod +x "$T/bin/$1"; }
fake ip <<'F'
#!/bin/sh
cat "$FAKE/route" 2>/dev/null
F
fake ping <<'F'
#!/bin/sh
[ -f "$FAKE/gateway-answers" ]
F
fake curl <<'F'
#!/bin/sh
[ -f "$FAKE/server-answers" ]
F
fake nmcli <<'F'
#!/bin/sh
case "$*" in
  *GENERAL.STATE*) echo "100 (connected)" ;;
  *GENERAL.CONNECTION*) echo "conn-$5" ;;
  *"connection up"*) echo "nmcli $*" >> "$FAKE/calls"; [ -f "$FAKE/up-fixes-it" ] && touch "$FAKE/gateway-answers"; true ;;
  *"connection show"*) echo "home:802-11-wireless" ;;
esac
F
fake systemctl <<'F'
#!/bin/sh
echo "systemctl $*" >> "$FAKE/calls"
F
fake sleep <<'F'
#!/bin/sh
exit 0
F

new() { # a healthy box on wifi, seen healthy once
  FAKE=$T/$1; export FAKE; mkdir -p "$FAKE/run"
  echo "default via 192.0.2.1 dev wlan0 proto dhcp metric 600" > "$FAKE/route"
  echo '{"kiosk_server": "https://jellyfin.example.com"}' > "$FAKE/tv.json"
  touch "$FAKE/gateway-answers" "$FAKE/server-answers"
  tick
  : > "$FAKE/calls"
}
tick() { # one timer run
  PATH="$T/bin:$PATH" STATE=$FAKE/run/wd LOG=$FAKE/log BOOT_DIR=$FAKE/boot \
    TV_JSON=$FAKE/tv.json WIRED_IFACE=none0 bash "$WD" >/dev/null 2>&1
}
ticks() { for _ in $(seq "$1"); do tick; done; }
is() { # description expected actual
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$2', got '$3'"; failed=1; fi
}
calls() { grep -c "$1" "$FAKE/calls"; }

new healthy; ticks 6
is "a healthy network is left alone" "" "$(cat "$FAKE/calls")"

new no-route; : > "$FAKE/route"; ticks 5
is "no route: the wifi connection is brought up" 5 "$(calls 'connection up home')"
is "no route for five minutes: one reboot" 1 "$(calls 'systemctl reboot')"

# 2026-12-22: the route was there, the network behind it was not.
new stalled; rm "$FAKE/gateway-answers" "$FAKE/server-answers"; tick
is "a stall re-ups the connection that holds the route" 1 "$(calls 'connection up conn-wlan0')"
is "and does not reboot at once" 0 "$(calls reboot)"
ticks 4
is "a stall for five minutes: one reboot" 1 "$(calls 'systemctl reboot')"

new stall-fixed; rm "$FAKE/gateway-answers" "$FAKE/server-answers"; touch "$FAKE/up-fixes-it"; ticks 6
is "a stall that re-upping fixes never reboots" 0 "$(calls reboot)"

new server-down; rm "$FAKE/server-answers"; ticks 6
is "a server that is off is not the TV's network" "" "$(cat "$FAKE/calls")"

new no-ping; rm "$FAKE/gateway-answers"; ticks 6
is "a router that ignores ping is fine while the server answers" "" "$(cat "$FAKE/calls")"

# After its reboot the box has not reached anything yet: a router that is off
# all night must cost one reboot, not one every five minutes.
new router-off; rm "$FAKE/gateway-answers" "$FAKE/server-answers"; ticks 5
rm -rf "$FAKE/run"; mkdir "$FAKE/run"; ticks 12
is "a router that stays off: one reboot, not a loop" 1 "$(calls 'systemctl reboot')"

exit $failed
