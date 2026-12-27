# Project Identity — `syspulse`

- **Slug:** `syspulse`
- **Language / Runtime:** Bash 4+/5+ (`set -euo pipefail`, portable POSIX helpers)
- **Category:** Linux Health-Snapshot, Diagnostics & Alerting CLI
- **Author:** S. M. Mohiuddin Khan Shiam
- **License:** MIT (`2026 S. M. Mohiuddin Khan Shiam`)
- **Version:** `0.1.0`
- **Design Invariant:** Strictly read-only, deterministic `--fixture-dir` testability, zero `eval`/`source` of config files, pure-Bash JSON escaping, deterministic exit codes (`0` ok, `1` warn, `2` critical, `3` usage/config error).

## Verification Status

- **Runtime Tests & Lint:** `NOT EXECUTED LOCALLY (CI-pending)` — Bash runtime checks (`tests/test_syspulse.sh` and `bash -n`) could not run locally because Git Bash is blocked by a Windows sandbox ACL error (`0xC0000022`), and `shellcheck` is not installed locally. Linux verification is configured via `.github/workflows/ci.yml` on `ubuntu-latest`.
- **Static Checks Run Locally:** Verified pure `LF` line endings across all 71 files, all 33 `sp_*` functions defined with zero missing references, zero `eval` invocations, and complete fixture sets (`healthy`: 12, `warning`: 12, `critical`: 12, `no_systemd`: 11).
