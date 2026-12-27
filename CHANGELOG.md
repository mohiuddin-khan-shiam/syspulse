# Changelog

All notable changes to `syspulse` will be documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] - 2026-12-27

### Added
- Initial `bin/syspulse` CLI supporting both repository layout (`lib/`) and FHS install layout (`lib/syspulse/`).
- Read-only collectors in `lib/collect.sh`: host metadata, CPU load per core, memory & swap usage, disk & inode usage, failed systemd units (graceful `skip` when absent), zombie process count, listening sockets (`ss` / `netstat` fallback), and TLS certificate expiry (`--cert host:port`).
- Safe threshold validation and whitelisted `KEY=VALUE` config parsing in `lib/thresholds.sh`.
- ANSI-safe text, pure-Bash escaped JSON, and Markdown formatters in `lib/format.sh`.
- Deterministic fixture sets (`healthy`, `warning`, `critical`, `no_systemd`) and standalone TAP v13 runner (`tests/test_syspulse.sh`).
- `Makefile`, `.shellcheckrc`, `.gitattributes`, community files, and GitHub Actions CI & maintenance workflows.
