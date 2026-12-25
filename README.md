# hearth-tv

A Jellyfin TV client for the Raspberry Pi, as a Debian package.

It is [jellyfin-mpv-shim](https://github.com/jellyfin/jellyfin-mpv-shim) (a
pinned upstream release plus a small kiosk patch) in its own virtualenv,
played through Raspberry Pi OS's `mpv` with the Pi's hardware HEVC decoder, on
a fullscreen [cage](https://github.com/cage-kiosk/cage) Wayland seat. The TV
shows a quick-connect code, nobody's login stays on it, and it signs out after
it has been idle. A timer-driven watchdog brings a dead wifi link back.

Target: Raspberry Pi OS Lite, trixie (Debian 13), arm64, Python 3.13.

## Install

Download `hearth-tv_<version>_arm64.deb` and `SHA256SUMS` from the
[releases](https://github.com/EricMarcantonio/hearth-tv/releases), then:

```bash
sha256sum -c --ignore-missing SHA256SUMS
sudo apt install ./hearth-tv_<version>_arm64.deb
```

Create the household file (see below), then start the TV as a user of your
choice. The package does not enable the TV on its own:

```bash
sudo systemctl enable --now hearth-tv@<user>.service
```

The user needs no groups of its own; the unit adds `video`, `render` and
`audio`. The wifi watchdog timer is enabled by the package.

## `/etc/hearth/tv.json`

The package's defaults (`/usr/share/hearth-tv/conf.json`) are merged with this
file at every start, and the result goes into the user's
`~/.config/jellyfin-mpv-shim/conf.json`. The file must be readable by the user
the unit runs as, and the unit fails with a message in the journal when it is
missing.

```json
{
    "kiosk_server": "https://jellyfin.example.com",
    "player_name": "Living Room"
}
```

- `kiosk_server`: your Jellyfin server's URL. Empty turns kiosk mode off.
- `player_name`: what phones list as a cast target and what Jellyfin's device
  list shows.
- Any other jellyfin-mpv-shim `conf.json` key is accepted as an override, for
  example `"kiosk_idle_minutes": 20`.

Keys set by the package or by this file win. Keys the shim wrote itself are
kept. A key you remove from `tv.json` is not removed from the user's
`conf.json`; set it to what "off" means instead.

Restart to apply a change: `sudo systemctl restart hearth-tv@<user>`.

### Wifi watchdog

`hearth-tv-wifi-watchdog.timer` runs `/usr/lib/hearth-tv/wifi-watchdog` once a
minute: with no default route, or when neither the router nor the Jellyfin
server answers, it brings the connection up again, and after five minutes of
failure it reboots. A router that stays off costs one reboot, not a loop. If the `tailscale` command exists it also
restarts a stuck `tailscaled`. Its log is `/var/log/wifi-watchdog.log`. To pick
the NetworkManager connection (the default is the first wifi connection),
create `/etc/hearth/wifi-watchdog.env` with `WIFI_CONN=<connection name>`.

## What is installed

| Path | What |
|---|---|
| `/opt/hearth-tv/` | the virtualenv; entry point `/opt/hearth-tv/bin/jellyfin-mpv-shim` |
| `/usr/lib/hearth-tv/` | `jellyfin-tv-start`, `merge-conf`, `tv-hdmi-card`, `wifi-watchdog` |
| `/usr/share/hearth-tv/` | `conf.json` (defaults), `mpv.conf` |
| `/usr/lib/systemd/system/` | `hearth-tv@.service`, `hearth-tv-wifi-watchdog.{service,timer}` |

## Build

The build runs in a `debian:trixie` arm64 container, so the compiled wheels in
the venv match the Pi's Python. On an arm64 host (an Apple silicon Mac with
Docker, or an arm64 CI runner) it is native:

```bash
make deb            # dist/hearth-tv_<VERSION>_arm64.deb
make test-install   # install it in a fresh trixie container and check it
scripts/lintian.sh dist/hearth-tv_*_arm64.deb
```

The build applies `shim/kiosk.patch` to the pinned sdist, runs the kiosk tests
and the upstream test modules listed in `shim/upstream-tests.txt`, installs the
wheel with exactly the versions in `shim/requirements.lock`, and smoke-tests
the result (import, pinned versions, `--help`).

Releases: set `VERSION`, merge, push a tag `vX.Y.Z`. The `release` workflow
builds, runs lintian and the install test, and publishes the `.deb` with a
`SHA256SUMS` file.

## Upgrading the shim

1. Edit `shim/UPSTREAM`: the new `VERSION` and the sdist's `SHA256`.
2. Run `shim/build.sh build`. If a hunk of the patch rejects, run
   `shim/build.sh prepare`, which unpacks and patches into `shim/work/`; fix
   the tree by hand, run `shim/build.sh save` to rewrite `shim/kiosk.patch`,
   and build again.
3. A listed upstream test that starts failing because the patch is stale must
   be fixed, not removed from `shim/upstream-tests.txt`.
4. Regenerate `shim/requirements.lock` (the recipe is in its header) and bump
   `VERSION`.

`build.sh` needs `python3` with `venv`, `pip` and `patch`; the container
installs them, a maintainer's own machine may need to.

## Licence

GPL-3.0, see `LICENSE`. jellyfin-mpv-shim and the pinned dependencies keep
their own licences.
