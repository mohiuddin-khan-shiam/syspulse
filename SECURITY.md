# Security Policy

## Supported Versions

| Version | Supported |
| --- | --- |
| `0.1.x` | Yes |

## Security Design

- Strictly **read-only** host telemetry collection.
- Config files (`--config`) are parsed via a safe `read -r` loop and `case` key whitelist; `eval` and `source` are never invoked on external config files.
- JSON output uses `sp_json_escape` to escape quotes, backslashes, and control characters (`0x00`–`0x1f`).
- External commands are invoked without shell interpolation of untrusted inputs.

## Reporting a Vulnerability

Please report vulnerabilities privately via GitHub's **Report a vulnerability** security advisory tab rather than filing a public issue. Include Bash version (`bash --version`), OS/distro, reproduction steps, and impact.
