PREFIX ?= /usr/local
SCRIPTS := bin/syspulse lib/thresholds.sh lib/collect.sh lib/format.sh tests/test_syspulse.sh

.PHONY: all lint test check install uninstall help

all: check

lint:
	@command -v shellcheck >/dev/null 2>&1 || { echo "shellcheck not installed" >&2; exit 1; }
	shellcheck -S warning -x $(SCRIPTS)

test:
	bash ./tests/test_syspulse.sh

check: lint test

install:
	install -d "$(DESTDIR)$(PREFIX)/bin" "$(DESTDIR)$(PREFIX)/lib/syspulse"
	install -m 0755 bin/syspulse "$(DESTDIR)$(PREFIX)/bin/syspulse"
	install -m 0644 lib/thresholds.sh lib/collect.sh lib/format.sh "$(DESTDIR)$(PREFIX)/lib/syspulse/"

uninstall:
	rm -f "$(DESTDIR)$(PREFIX)/bin/syspulse"
	rm -rf "$(DESTDIR)$(PREFIX)/lib/syspulse"

help:
	@echo "Targets: lint, test, check, install, uninstall"
