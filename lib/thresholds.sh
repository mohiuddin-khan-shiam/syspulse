#!/usr/bin/env bash
# Threshold defaults, validation, safe KEY=VALUE config parsing, and status algebra.

# shellcheck disable=SC2034
sp_init_defaults() {
    SP_FIXTURE_DIR=""
    SP_DRY_RUN=0
    SP_USE_COLOR=0

    SP_CPU_WARN="1.50"
    SP_CPU_CRIT="3.00"
    SP_MEM_WARN=80
    SP_MEM_CRIT=90
    SP_DISK_WARN=80
    SP_DISK_CRIT=90
    SP_INODE_WARN=80
    SP_INODE_CRIT=90
    SP_ZOMBIE_WARN=1
    SP_ZOMBIE_CRIT=5
    SP_CERT_WARN_DAYS=30
    SP_CERT_CRIT_DAYS=7

    SP_OVERALL_STATUS="ok"
    SP_CERT_TARGETS=()
}

sp_die_usage() {
    printf 'syspulse: error: %s\n' "$1" >&2
    exit 3
}

sp_is_uint() {
    [[ "$1" =~ ^[0-9]+$ ]]
}

sp_is_float() {
    [[ "$1" =~ ^[0-9]+(\.[0-9]+)?$ ]]
}

sp_float_ge() {
    awk -v a="$1" -v b="$2" 'BEGIN { exit !(a + 0 >= b + 0) }'
}

sp_float_gt() {
    awk -v a="$1" -v b="$2" 'BEGIN { exit !(a + 0 > b + 0) }'
}

sp_load_config() {
    local file="$1"
    if [[ ! -f "${file}" || ! -r "${file}" ]]; then
        sp_die_usage "Config file not found or unreadable: ${file}"
    fi

    local line_no=0
    local raw key val
    while IFS= read -r raw || [[ -n "${raw}" ]]; do
        line_no=$((line_no + 1))
        # Strip trailing CR for CRLF safety
        raw="${raw%$'\r'}"
        # Trim leading/trailing whitespace
        raw="${raw#"${raw%%[![:space:]]*}"}"
        raw="${raw%"${raw##*[![:space:]]}"}"

        [[ -z "${raw}" || "${raw}" == \#* ]] && continue

        if [[ "${raw}" != *=* ]]; then
            sp_die_usage "Invalid config line ${line_no} in ${file}: expected KEY=VALUE"
        fi

        key="${raw%%=*}"
        val="${raw#*=}"
        key="${key%"${key##*[![:space:]]}"}"
        val="${val#"${val%%[![:space:]]*}"}"

        case "${key}" in
            CPU_WARN)       SP_CPU_WARN="${val}" ;;
            CPU_CRIT)       SP_CPU_CRIT="${val}" ;;
            MEM_WARN)       SP_MEM_WARN="${val}" ;;
            MEM_CRIT)       SP_MEM_CRIT="${val}" ;;
            DISK_WARN)      SP_DISK_WARN="${val}" ;;
            DISK_CRIT)      SP_DISK_CRIT="${val}" ;;
            INODE_WARN)     SP_INODE_WARN="${val}" ;;
            INODE_CRIT)     SP_INODE_CRIT="${val}" ;;
            ZOMBIE_WARN)    SP_ZOMBIE_WARN="${val}" ;;
            ZOMBIE_CRIT)    SP_ZOMBIE_CRIT="${val}" ;;
            CERT_WARN_DAYS) SP_CERT_WARN_DAYS="${val}" ;;
            CERT_CRIT_DAYS) SP_CERT_CRIT_DAYS="${val}" ;;
            *)
                sp_die_usage "Unsupported config key '${key}' at line ${line_no} in ${file}"
                ;;
        esac
    done < "${file}"
}

sp_validate_pct_pair() {
    local name="$1" warn="$2" crit="$3"
    sp_is_uint "${warn}" || sp_die_usage "${name} warn must be an integer 0..100 (got '${warn}')"
    sp_is_uint "${crit}" || sp_die_usage "${name} crit must be an integer 0..100 (got '${crit}')"
    if (( warn > 100 || crit > 100 )); then
        sp_die_usage "${name} thresholds must be between 0 and 100"
    fi
    if (( warn > crit )); then
        sp_die_usage "${name} warn (${warn}) cannot exceed crit (${crit})"
    fi
}

sp_validate_all_thresholds() {
    sp_is_float "${SP_CPU_WARN}" || sp_die_usage "--cpu-warn must be a non-negative number (got '${SP_CPU_WARN}')"
    sp_is_float "${SP_CPU_CRIT}" || sp_die_usage "--cpu-crit must be a non-negative number (got '${SP_CPU_CRIT}')"
    if sp_float_gt "${SP_CPU_WARN}" "${SP_CPU_CRIT}"; then
        sp_die_usage "--cpu-warn (${SP_CPU_WARN}) cannot exceed --cpu-crit (${SP_CPU_CRIT})"
    fi

    sp_validate_pct_pair "mem" "${SP_MEM_WARN}" "${SP_MEM_CRIT}"
    sp_validate_pct_pair "disk" "${SP_DISK_WARN}" "${SP_DISK_CRIT}"
    sp_validate_pct_pair "inode" "${SP_INODE_WARN}" "${SP_INODE_CRIT}"

    sp_is_uint "${SP_ZOMBIE_WARN}" || sp_die_usage "--zombie-warn must be a non-negative integer (got '${SP_ZOMBIE_WARN}')"
    sp_is_uint "${SP_ZOMBIE_CRIT}" || sp_die_usage "--zombie-crit must be a non-negative integer (got '${SP_ZOMBIE_CRIT}')"
    if (( SP_ZOMBIE_WARN > SP_ZOMBIE_CRIT )); then
        sp_die_usage "--zombie-warn (${SP_ZOMBIE_WARN}) cannot exceed --zombie-crit (${SP_ZOMBIE_CRIT})"
    fi

    sp_is_uint "${SP_CERT_WARN_DAYS}" || sp_die_usage "--cert-warn-days must be a non-negative integer (got '${SP_CERT_WARN_DAYS}')"
    sp_is_uint "${SP_CERT_CRIT_DAYS}" || sp_die_usage "--cert-crit-days must be a non-negative integer (got '${SP_CERT_CRIT_DAYS}')"
    if (( SP_CERT_CRIT_DAYS > SP_CERT_WARN_DAYS )); then
        sp_die_usage "--cert-crit-days (${SP_CERT_CRIT_DAYS}) cannot exceed --cert-warn-days (${SP_CERT_WARN_DAYS})"
    fi
}

sp_eval_ge() {
    local value="$1" warn="$2" crit="$3"
    if sp_float_ge "${value}" "${crit}"; then
        printf 'critical'
    elif sp_float_ge "${value}" "${warn}"; then
        printf 'warn'
    else
        printf 'ok'
    fi
}

sp_eval_le_int() {
    local value="$1" warn="$2" crit="$3"
    if (( value <= crit )); then
        printf 'critical'
    elif (( value <= warn )); then
        printf 'warn'
    else
        printf 'ok'
    fi
}

sp_status_rank() {
    case "$1" in
        critical) printf '3' ;;
        warn)     printf '2' ;;
        skip)     printf '1' ;;
        ok|*)     printf '0' ;;
    esac
}

sp_update_overall() {
    local candidate="$1"
    local cur_rank cand_rank
    cur_rank="$(sp_status_rank "${SP_OVERALL_STATUS}")"
    cand_rank="$(sp_status_rank "${candidate}")"
    # 'skip' must never downgrade 'ok' to a non-ok overall status
    if [[ "${candidate}" == "skip" ]]; then
        return 0
    fi
    if (( cand_rank > cur_rank )); then
        SP_OVERALL_STATUS="${candidate}"
    fi
}

sp_status_to_exit_code() {
    case "$1" in
        critical) printf '2' ;;
        warn)     printf '1' ;;
        ok|*)     printf '0' ;;
    esac
}
