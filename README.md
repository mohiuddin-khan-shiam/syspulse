# syspulse

Portable, read-only Linux health-snapshot, diagnostics & alerting CLI written in clean Bash 4+/5+ (`set -euo pipefail`).

## Features

- **System Telemetry (read-only):** CPU load per core (`/proc/loadavg` + `nproc`/`/proc/cpuinfo`), memory and swap pressure (`/proc/meminfo`), disk & inode utilization (`df -P -k` / `df -P -i`), failed systemd units (`systemctl --failed`, graceful `skip` when systemd is absent), zombie process count (`ps`), and open listening sockets (`ss` with `netstat` fallback).
- **TLS Certificate Expiry (`--cert host:port`):** Repeatable expiry checks via `openssl s_client` / `openssl x509` (or fixture lookup under `--fixture-dir`).
- **Safe Output Formats (`--format text|json|markdown`):**
  - ANSI-safe terminal text (auto-disabled when piped, `--no-color`, or `NO_COLOR` set).
  - Pure-Bash escaped JSON (zero `jq`/`python` dependency; escapes quotes, backslashes, and control characters `0x00`–`0x1f`).
  - Markdown report with pipe/newline escaping.
- **Deterministic Exit Codes:** `0` ok, `1` warn, `2` critical, `3` usage/configuration error.
- **Safe Config Loader (`--config FILE`):** Parses whitelisted `KEY=VALUE` pairs with `read -r` and `case` — never calls `eval` or `source` on config files.
- **Deterministic Testing (`--fixture-dir DIR`):** Runs full end-to-end checks on any machine without touching real `/proc` or system daemons.

## Quick Start

```bash
# Live host snapshot (text)
./bin/syspulse

# JSON snapshot with TLS expiry check
./bin/syspulse --format json --cert example.com:443

# Deterministic run against bundled fixtures
./bin/syspulse --fixture-dir tests/fixtures/healthy --cert api.example.com:443 --no-color
./bin/syspulse --fixture-dir tests/fixtures/critical --cert api.example.com:443 --format json

# Markdown report with custom thresholds
./bin/syspulse --disk-warn 75 --disk-crit 90 --format markdown
```

## Project Layout

```text
syspulse/
├── bin/syspulse                  # CLI entrypoint (supports repo and FHS install layouts)
├── lib/
│   ├── thresholds.sh             # Defaults, validation, safe KEY=VALUE config parser, status algebra
│   ├── collect.sh                # Read-only collectors + --fixture-dir support
│   └── format.sh                 # Pure-Bash JSON escaper, ANSI-safe text, Markdown renderer
├── tests/
│   ├── test_syspulse.sh          # Standalone TAP v13 test suite
│   └── fixtures/
│       ├── healthy/              # Expected exit 0
│       ├── warning/              # Expected exit 1
│       ├── critical/             # Expected exit 2 (+ quotes/backslashes for JSON escaping)
│       └── no_systemd/           # Expected exit 0 with systemd_failed=skip
├── Makefile
└── .shellcheckrc
```

## Running Tests & Lint

```bash
# ShellCheck static analysis
make lint

# Standalone TAP v13 fixture tests
make test

# Both lint and tests
make check
```

## Verification Status

**`NOT EXECUTED LOCALLY (CI-pending)`** — Bash runtime tests (`tests/test_syspulse.sh` and `bash -n`) were not executed locally because Git Bash (`C:\Program Files\Git\bin\bash.exe`) fails inside the Windows sandbox with ACL error `0xC0000022`, and `shellcheck` is not installed on this workstation. Both ShellCheck and the full TAP v13 fixture suite are configured to run on `ubuntu-latest` in [`.github/workflows/ci.yml`](.github/workflows/ci.yml).

Static checks completed locally: pure `LF` line endings across all 71 files, all 33 `sp_*` functions defined with 0 missing references, 0 `eval` invocations, and fixture file counts verified (`healthy`: 12, `warning`: 12, `critical`: 12, `no_systemd`: 11).

## License

MIT License — Copyright (c) 2026 S. M. Mohiuddin Khan Shiam. See [LICENSE](LICENSE).
