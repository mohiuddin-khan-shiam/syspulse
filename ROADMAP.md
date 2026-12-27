# Roadmap

## v0.2.0
- Optional `--check` / `--skip` selectors to run individual diagnostic subsystems.
- Prometheus textfile exposition output format (`--format prom`).
- Configurable JSON/YAML alert rule profiles and webhook payload helper script (opt-in).

## v0.3.0
- systemd timer + service example unit files (read-only Least-Privilege sandboxing).
- OpenMetrics / journald error-rate summary check (graceful skip when absent).
- Container cgroup v2 memory/CPU throttling collector.
