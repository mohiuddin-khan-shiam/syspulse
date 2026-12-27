# Contributing to syspulse

Thank you for contributing to `syspulse`!

## Guidelines

1. **Bash 4+/5+ Safety:** Every executable script must use `#!/usr/bin/env bash` and `set -euo pipefail`, quote variable expansions (`"${var}"`), and pass `shellcheck -x`.
2. **LF Line Endings:** Keep all scripts, fixtures, `Makefile`, and YAML files with Unix `LF` line endings (enforced by `.gitattributes`).
3. **Read-Only & Injection-Safe:** Never mutate host state, never use `eval` or `source` on user config files, and pass untrusted strings through `sp_json_escape` or `sp_md_escape`.
4. **Fixture Tests:** Every new collector or threshold must include fixture-backed assertions in `tests/test_syspulse.sh`.

## Running Checks

```bash
make lint
make test
```
