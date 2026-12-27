#!/usr/bin/env bash
# ANSI-safe text, pure-Bash escaped JSON, and Markdown formatters for syspulse.

sp_json_escape() {
    local s="$1"
    local out=""
    local i len ch ord hex
    len="${#s}"
    for (( i = 0; i < len; i++ )); do
        ch="${s:i:1}"
        case "${ch}" in
            '\\') out+='\\\\' ;;
            '"')  out+='\\"' ;;
            $'\b') out+='\\b' ;;
            $'\f') out+='\\f' ;;
            $'\n') out+='\\n' ;;
            $'\r') out+='\\r' ;;
            $'\t') out+='\\t' ;;
            *)
                printf -v ord '%d' "'${ch}"
                if (( ord >= 0 && ord < 32 )); then
                    printf -v hex '\\u%04x' "${ord}"
                    out+="${hex}"
                else
                    out+="${ch}"
                fi
                ;;
        esac
    done
    printf '%s' "${out}"
}

sp_md_escape() {
    local s="$1"
    s="${s//$'\r'/ }"
    s="${s//$'\n'/ }"
    s="${s//|/\\|}"
    printf '%s' "${s}"
}

sp_badge() {
    local st="$1"
    local upper
    case "${st}" in
        ok)       upper="OK" ;;
        warn)     upper="WARN" ;;
        critical) upper="CRITICAL" ;;
        skip)     upper="SKIP" ;;
        *)        upper="${st}" ;;
    esac

    if [[ "${SP_USE_COLOR}" -eq 1 ]]; then
        case "${st}" in
            ok)       printf '\033[32m%s\033[0m' "${upper}" ;;
            warn)     printf '\033[33m%s\033[0m' "${upper}" ;;
            critical) printf '\033[31m%s\033[0m' "${upper}" ;;
            skip)     printf '\033[36m%s\033[0m' "${upper}" ;;
            *)        printf '%s' "${upper}" ;;
        esac
    else
        printf '%s' "${upper}"
    fi
}

sp_render_text() {
    local exit_code="$1"
    local rec name st val thr msg

    printf 'syspulse %s — Host: %s | Kernel: %s | Uptime: %s\n' \
        "${SYSPULSE_VERSION}" "${SP_HOST_NAME}" "${SP_KERNEL_RELEASE}" "${SP_UPTIME_HUMAN}"
    printf 'Timestamp: %s | Overall: %s (exit=%s)\n' \
        "${SP_TIMESTAMP_UTC}" "$(sp_badge "${SP_OVERALL_STATUS}")" "${exit_code}"
    printf '\n'
    printf '%-20s %-10s %-14s %s\n' 'CHECK' 'STATUS' 'VALUE' 'DETAIL'
    printf '%-20s %-10s %-14s %s\n' '--------------------' '----------' '--------------' '------------------------------'

    for rec in "${SP_CHECKS[@]}"; do
        IFS='|' read -r name st val thr msg <<< "${rec}"
        printf '%-20s %-10s %-14s %s\n' "${name}" "$(sp_badge "${st}")" "${val}" "${msg}"
    done

    if [[ ${#SP_FAILED_UNITS[@]} -gt 0 ]]; then
        printf '\nFailed systemd units (%d):\n' "${#SP_FAILED_UNITS[@]}"
        local unit
        for unit in "${SP_FAILED_UNITS[@]}"; do
            printf '  - %s\n' "${unit}"
        done
    fi

    if [[ ${#SP_CERTS[@]} -gt 0 ]]; then
        printf '\nTLS certificates (%d):\n' "${#SP_CERTS[@]}"
        local crec ctarget cdays cst cdetail
        for crec in "${SP_CERTS[@]}"; do
            IFS='|' read -r ctarget cdays cst cdetail <<< "${crec}"
            printf '  - %s [%s] days=%s (%s)\n' "${ctarget}" "$(sp_badge "${cst}")" "${cdays}" "${cdetail}"
        done
    fi
}

sp_render_json() {
    local exit_code="$1"
    local i first rec

    printf '{\n'
    printf '  "schema_version": "1.0",\n'
    printf '  "tool": "syspulse",\n'
    printf '  "tool_version": "%s",\n' "$(sp_json_escape "${SYSPULSE_VERSION}")"
    printf '  "read_only": true,\n'
    printf '  "overall_status": "%s",\n' "$(sp_json_escape "${SP_OVERALL_STATUS}")"
    printf '  "exit_code": %s,\n' "${exit_code}"
    printf '  "timestamp_utc": "%s",\n' "$(sp_json_escape "${SP_TIMESTAMP_UTC}")"
    printf '  "host": {\n'
    printf '    "hostname": "%s",\n' "$(sp_json_escape "${SP_HOST_NAME}")"
    printf '    "kernel": "%s",\n' "$(sp_json_escape "${SP_KERNEL_RELEASE}")"
    printf '    "uptime": "%s"\n' "$(sp_json_escape "${SP_UPTIME_HUMAN}")"
    printf '  },\n'
    printf '  "metrics": {\n'
    printf '    "cpu": { "load1": "%s", "load5": "%s", "load15": "%s", "cores": %s, "load_per_core": "%s" },\n' \
        "$(sp_json_escape "${SP_CPU_LOAD1}")" "$(sp_json_escape "${SP_CPU_LOAD5}")" "$(sp_json_escape "${SP_CPU_LOAD15}")" \
        "${SP_CPU_CORES}" "$(sp_json_escape "${SP_CPU_LOAD_PER_CORE}")"
    printf '    "memory": { "total_kb": %s, "available_kb": %s, "used_pct": "%s", "swap_total_kb": %s, "swap_free_kb": %s, "swap_used_pct": "%s" },\n' \
        "${SP_MEM_TOTAL_KB}" "${SP_MEM_AVAIL_KB}" "$(sp_json_escape "${SP_MEM_USED_PCT}")" \
        "${SP_SWAP_TOTAL_KB}" "${SP_SWAP_FREE_KB}" "$(sp_json_escape "${SP_SWAP_USED_PCT}")"
    printf '    "zombies": %s,\n' "${SP_ZOMBIE_COUNT}"
    printf '    "systemd_state": "%s"\n' "$(sp_json_escape "${SP_SYSTEMD_STATE}")"
    printf '  },\n'

    printf '  "checks": [\n'
    first=1
    for rec in "${SP_CHECKS[@]}"; do
        local name st val thr msg
        IFS='|' read -r name st val thr msg <<< "${rec}"
        (( first == 0 )) && printf ',\n'
        first=0
        printf '    { "name": "%s", "status": "%s", "value": "%s", "threshold": "%s", "message": "%s" }' \
            "$(sp_json_escape "${name}")" "$(sp_json_escape "${st}")" "$(sp_json_escape "${val}")" \
            "$(sp_json_escape "${thr}")" "$(sp_json_escape "${msg}")"
    done
    printf '\n  ],\n'

    printf '  "disks": [\n'
    first=1
    for rec in "${SP_DISKS[@]}"; do
        local kind fs mount used total pct dst
        IFS='|' read -r kind fs mount used total pct dst <<< "${rec}"
        (( first == 0 )) && printf ',\n'
        first=0
        printf '    { "kind": "%s", "filesystem": "%s", "mount": "%s", "used": "%s", "total": "%s", "used_pct": %s, "status": "%s" }' \
            "$(sp_json_escape "${kind}")" "$(sp_json_escape "${fs}")" "$(sp_json_escape "${mount}")" \
            "$(sp_json_escape "${used}")" "$(sp_json_escape "${total}")" "${pct}" "$(sp_json_escape "${dst}")"
    done
    printf '\n  ],\n'

    printf '  "failed_units": ['
    for (( i = 0; i < ${#SP_FAILED_UNITS[@]}; i++ )); do
        (( i > 0 )) && printf ', '
        printf '"%s"' "$(sp_json_escape "${SP_FAILED_UNITS[i]}")"
    done
    printf '],\n'

    printf '  "listening_sockets": [\n'
    first=1
    for rec in "${SP_SOCKETS[@]}"; do
        local proto sstate laddr
        IFS='|' read -r proto sstate laddr <<< "${rec}"
        (( first == 0 )) && printf ',\n'
        first=0
        printf '    { "proto": "%s", "state": "%s", "local_address": "%s" }' \
            "$(sp_json_escape "${proto}")" "$(sp_json_escape "${sstate}")" "$(sp_json_escape "${laddr}")"
    done
    printf '\n  ],\n'

    printf '  "certificates": [\n'
    first=1
    for rec in "${SP_CERTS[@]}"; do
        local ctarget cdays cst cdetail
        IFS='|' read -r ctarget cdays cst cdetail <<< "${rec}"
        (( first == 0 )) && printf ',\n'
        first=0
        printf '    { "target": "%s", "days_remaining": %s, "status": "%s", "detail": "%s" }' \
            "$(sp_json_escape "${ctarget}")" "${cdays}" "$(sp_json_escape "${cst}")" "$(sp_json_escape "${cdetail}")"
    done
    printf '\n  ]\n'
    printf '}\n'
}

sp_render_markdown() {
    local exit_code="$1"
    local rec

    printf '# syspulse Health Report\n\n'
    printf 'Host: `%s` | Kernel: `%s` | Uptime: `%s`\n' \
        "$(sp_md_escape "${SP_HOST_NAME}")" "$(sp_md_escape "${SP_KERNEL_RELEASE}")" "$(sp_md_escape "${SP_UPTIME_HUMAN}")"
    printf 'Timestamp: `%s` | Overall Status: **%s** (Exit Code: `%s`)\n\n' \
        "$(sp_md_escape "${SP_TIMESTAMP_UTC}")" "${SP_OVERALL_STATUS}" "${exit_code}"

    printf '## Checks\n\n'
    printf '| Check | Status | Value | Threshold | Detail |\n'
    printf '| --- | --- | --- | --- | --- |\n'
    for rec in "${SP_CHECKS[@]}"; do
        local name st val thr msg
        IFS='|' read -r name st val thr msg <<< "${rec}"
        printf '| `%s` | **%s** | `%s` | `%s` | %s |\n' \
            "$(sp_md_escape "${name}")" "$(sp_md_escape "${st}")" "$(sp_md_escape "${val}")" \
            "$(sp_md_escape "${thr}")" "$(sp_md_escape "${msg}")"
    done

    if [[ ${#SP_DISKS[@]} -gt 0 ]]; then
        printf '\n## Disk & Inode Usage\n\n'
        printf '| Kind | Filesystem | Mount | Used | Total | Used %% | Status |\n'
        printf '| --- | --- | --- | ---: | ---: | ---: | --- |\n'
        for rec in "${SP_DISKS[@]}"; do
            local kind fs mount used total pct dst
            IFS='|' read -r kind fs mount used total pct dst <<< "${rec}"
            printf '| %s | `%s` | `%s` | %s | %s | %s%% | **%s** |\n' \
                "$(sp_md_escape "${kind}")" "$(sp_md_escape "${fs}")" "$(sp_md_escape "${mount}")" \
                "$(sp_md_escape "${used}")" "$(sp_md_escape "${total}")" "${pct}" "$(sp_md_escape "${dst}")"
        done
    fi

    if [[ ${#SP_FAILED_UNITS[@]} -gt 0 ]]; then
        printf '\n## Failed systemd Units\n\n'
        local unit
        for unit in "${SP_FAILED_UNITS[@]}"; do
            printf -- '- `%s`\n' "$(sp_md_escape "${unit}")"
        done
    fi

    if [[ ${#SP_CERTS[@]} -gt 0 ]]; then
        printf '\n## TLS Certificates\n\n'
        printf '| Target | Days Remaining | Status | Detail |\n'
        printf '| --- | ---: | --- | --- |\n'
        for rec in "${SP_CERTS[@]}"; do
            local ctarget cdays cst cdetail
            IFS='|' read -r ctarget cdays cst cdetail <<< "${rec}"
            printf '| `%s` | %s | **%s** | %s |\n' \
                "$(sp_md_escape "${ctarget}")" "${cdays}" "$(sp_md_escape "${cst}")" "$(sp_md_escape "${cdetail}")"
        done
    fi

    printf '\n---\n_Generated by syspulse %s (read-only diagnostics)._\n' "${SYSPULSE_VERSION}"
}
