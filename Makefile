.PHONY: deb test-install test-watchdog lint check clean
VERSION := $(shell cat VERSION)
DEB := dist/hearth-tv_$(VERSION)_arm64.deb

# The .deb, built in a debian:trixie arm64 container.
deb:
	scripts/build-deb.sh

test-install: $(DEB)
	scripts/install-test.sh $(DEB)

lint:
	shellcheck --severity=warning src/usr/lib/hearth-tv/jellyfin-tv-start src/usr/lib/hearth-tv/tv-hdmi-card \
	  src/usr/lib/hearth-tv/wifi-watchdog scripts/*.sh shim/build.sh packaging/postinst packaging/prerm packaging/postrm

# On Linux; the script says how to run it from a Mac.
test-watchdog:
	scripts/watchdog-test.sh

check: lint
	scripts/check-public.sh

clean:
	rm -rf dist shim/work shim/cache shim/dist
