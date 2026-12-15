# Makefile for git-release-updater.
#
# `make install` installs the updater, the templated systemd units and the
# configuration directory. Per-instance EnvironmentFiles are installed by the
# operator from examples/ so that secrets and host names stay out of packages.

PREFIX ?= /usr/local
BINDIR ?= $(PREFIX)/bin
UNITDIR ?= /etc/systemd/system
CONFIGDIR ?= /etc/git-release-update
DESTDIR ?=

.PHONY: all check test shellcheck install uninstall

all: check

check: shellcheck test

test:
	bash tests/run.sh

shellcheck:
	@command -v shellcheck >/dev/null 2>&1 || { echo "shellcheck is not installed" >&2; exit 1; }
	shellcheck git-release-update tests/lib.sh tests/run.sh tests/cases/*.sh

install:
	install -d -m 0755 "$(DESTDIR)$(BINDIR)"
	install -m 0755 git-release-update "$(DESTDIR)$(BINDIR)/git-release-update"
	install -d -m 0755 "$(DESTDIR)$(UNITDIR)"
	install -m 0644 systemd/git-release-update@.service "$(DESTDIR)$(UNITDIR)/git-release-update@.service"
	install -m 0644 systemd/git-release-update@.timer "$(DESTDIR)$(UNITDIR)/git-release-update@.timer"
	install -d -m 0755 "$(DESTDIR)$(CONFIGDIR)"
	@echo "Next: install a configuration file, then reload and enable the timer:"
	@echo "  install -m 0600 examples/<consumer>.env.example $(DESTDIR)$(CONFIGDIR)/<consumer>.env"
	@echo "  systemctl daemon-reload"
	@echo "  systemctl enable --now git-release-update@<consumer>.timer"

uninstall:
	rm -f "$(DESTDIR)$(BINDIR)/git-release-update"
	rm -f "$(DESTDIR)$(UNITDIR)/git-release-update@.service"
	rm -f "$(DESTDIR)$(UNITDIR)/git-release-update@.timer"
	@echo "Configuration in $(DESTDIR)$(CONFIGDIR) was left in place."
