#!/usr/bin/env bash
# shellcheck disable=SC2034
# Read-only Linux telemetry collectors with deterministic --fixture-dir support.

# Check records: pipe-delimited "name|status|value|threshold|message"
SP_CHECKS=()
SP_DISKS=()
SP_FAILED_UNITS=()
SP_SOCKETS=()
SP_CERTS=()

SP_HOST_NAME="unknown"
SP_KERNEL_RELEASE="unknown"
SP_UPTIME_HUMAN="unknown"
SP_TIMESTAMP_UTC=""

SP_CPU_LOAD1="0.00"
SP_CPU_LOAD5="0.00"
SP_CPU_LOAD15="0.00"
SP_CPU_CORES=1
SP_CPU_LOAD_PER_CORE="0.00"

SP_MEM_TOTAL_KB=0
SP_MEM_AVAIL_KB=0
SP_MEM_USED_PCT="0.0"
SP_SWAP_TOTAL_KB=0
SP_SWAP_FREE_KB=0
SP_SWAP_USED_PCT="0.0"

SP_ZOMBIE_COUNT=0
SP_SYSTEMD_STATE="checked"

sp_add_check() {
    local name="$1" status="$2" value="$3" threshold="$4" msg="$5"
    SP_CHECKS+=("${name}|${status}|${value}|${threshold}|${msg}")
    sp_update_overall "${status}"
}

sp_read_fixture_or_file() {
    local fixture_name="$1" live_path="$2"
    if [[ -n "${SP_FIXTURE_DIR}" ]]; then
        local fpath="${SP_FIXTURE_DIR}/${fixture_name}"
        if [[ -f "${fpath}" ]]; then
            cat -- "${fpath}"
            return 0
        fi
        return 1
    fi
    if [[ -r "${live_path}" ]]; then
        cat -- "${live_path}"
        return 0
    fi
    return 1
}

sp_collect_host() {
    SP_TIMESTAMP_UTC="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"

    if [[ -n "${SP_FIXTURE_DIR}" && -f "${SP_FIXTURE_DIR}/hostname" ]]; then
        SP_HOST_NAME="$(head -n 1 -- "${SP_FIXTURE_DIR}/hostname" | tr -d '\r')"
    elif command -v hostname >/dev/null 2>&1; then
        SP_HOST_NAME="$(hostname 2>/dev/null || printf 'unknown')"
    elif [[ -r /proc/sys/kernel/hostname ]]; then
        SP_HOST_NAME="$(head -n 1 /proc/sys/kernel/hostname)"
    fi

    if [[ -n "${SP_FIXTURE_DIR}" && -f "${SP_FIXTURE_DIR}/uname" ]]; then
        SP_KERNEL_RELEASE="$(head -n 1 -- "${SP_FIXTURE_DIR}/uname" | tr -d '\r')"
    elif command -v uname >/dev/null 2>&1; then
        SP_KERNEL_RELEASE="$(uname -r 2>/dev/null || printf 'unknown')"
    fi

    local up_raw=""
    if up_raw="$(sp_read_fixture_or_file "uptime" "/proc/uptime" 2>/dev/null)"; then
        local up_secs="${up_raw%% *}"
        up_secs="${up_secs%%.*}"
        if sp_is_uint "${up_secs}"; then
            local days hours mins
            days=$((up_secs / 86400))
            hours=$(((up_secs % 86400) / 3600))
            mins=$(((up_secs % 3600) / 60))
            SP_UPTIME_HUMAN="${days}d ${hours}h ${mins}m"
        fi
    fi
}

sp_collect_cpu() {
    local load_raw=""
    if ! load_raw="$(sp_read_fixture_or_file "loadavg" "/proc/loadavg" 2>/dev/null)"; then
        sp_add_check "cpu_load" "skip" "n/a" "warn>=${SP_CPU_WARN},crit>=${SP_CPU_CRIT}" "loadavg unavailable"
        return 0
    fi

    read -r SP_CPU_LOAD1 SP_CPU_LOAD5 SP_CPU_LOAD15 _ <<< "${load_raw}"
    SP_CPU_LOAD1="${SP_CPU_LOAD1%$'\r'}"
    SP_CPU_LOAD5="${SP_CPU_LOAD5%$'\r'}"
    SP_CPU_LOAD15="${SP_CPU_LOAD15%$'\r'}"

    local cores=0
    if [[ -n "${SP_FIXTURE_DIR}" ]]; then
        if [[ -f "${SP_FIXTURE_DIR}/cpuinfo" ]]; then
            cores="$(grep -c '^processor' -- "${SP_FIXTURE_DIR}/cpuinfo" || true)"
        fi
    elif command -v nproc >/dev/null 2>&1; then
        cores="$(nproc 2>/dev/null || printf '0')"
    elif [[ -r /proc/cpuinfo ]]; then
        cores="$(grep -c '^processor' /proc/cpuinfo || true)"
    fi

    if ! sp_is_uint "${cores}" || (( cores < 1 )); then
        cores=1
    fi
    SP_CPU_CORES="${cores}"

    SP_CPU_LOAD_PER_CORE="$(awk -v l="${SP_CPU_LOAD1}" -v c="${SP_CPU_CORES}" 'BEGIN { printf "%.2f", (l + 0) / (c + 0) }')"
    local st
    st="$(sp_eval_ge "${SP_CPU_LOAD_PER_CORE}" "${SP_CPU_WARN}" "${SP_CPU_CRIT}")"
    sp_add_check "cpu_load" "${st}" "${SP_CPU_LOAD_PER_CORE}" "warn>=${SP_CPU_WARN},crit>=${SP_CPU_CRIT}" "load1=${SP_CPU_LOAD1} load5=${SP_CPU_LOAD5} load15=${SP_CPU_LOAD15} cores=${SP_CPU_CORES}"
}

sp_collect_memory() {
    local mem_raw=""
    if ! mem_raw="$(sp_read_fixture_or_file "meminfo" "/proc/meminfo" 2>/dev/null)"; then
        sp_add_check "memory_usage" "skip" "n/a" "warn>=${SP_MEM_WARN}%,crit>=${SP_MEM_CRIT}%" "meminfo unavailable"
        return 0
    fi

    local total=0 avail=0 free=0 buffers=0 cached=0 swap_total=0 swap_free=0
    local has_avail=0
    local line key val
    while IFS= read -r line || [[ -n "${line}" ]]; do
        line="${line%$'\r'}"
        key="${line%%:*}"
        val="${line#*:}"
        val="${val#"${val%%[![:space:]]*}"}"
        val="${val%% *}"
        sp_is_uint "${val}" || continue
        case "${key}" in
            MemTotal)     total="${val}" ;;
            MemAvailable) avail="${val}"; has_avail=1 ;;
            MemFree)      free="${val}" ;;
            Buffers)      buffers="${val}" ;;
            Cached)       cached="${val}" ;;
            SwapTotal)    swap_total="${val}" ;;
            SwapFree)     swap_free="${val}" ;;
        esac
    done <<< "${mem_raw}"

    if (( has_avail == 0 )); then
        avail=$((free + buffers + cached))
    fi

    SP_MEM_TOTAL_KB="${total}"
    SP_MEM_AVAIL_KB="${avail}"
    SP_SWAP_TOTAL_KB="${swap_total}"
    SP_SWAP_FREE_KB="${swap_free}"

    if (( total <= 0 )); then
        sp_add_check "memory_usage" "skip" "n/a" "warn>=${SP_MEM_WARN}%,crit>=${SP_MEM_CRIT}%" "MemTotal is 0"
        return 0
    fi

    SP_MEM_USED_PCT="$(awk -v t="${total}" -v a="${avail}" 'BEGIN { printf "%.1f", ((t - a) / t) * 100 }')"
    if (( swap_total > 0 )); then
        SP_SWAP_USED_PCT="$(awk -v t="${swap_total}" -v f="${swap_free}" 'BEGIN { printf "%.1f", ((t - f) / t) * 100 }')"
    else
        SP_SWAP_USED_PCT="0.0"
    fi

    local st
    st="$(sp_eval_ge "${SP_MEM_USED_PCT}" "${SP_MEM_WARN}" "${SP_MEM_CRIT}")"
    sp_add_check "memory_usage" "${st}" "${SP_MEM_USED_PCT}%" "warn>=${SP_MEM_WARN}%,crit>=${SP_MEM_CRIT}%" "total_kb=${total} available_kb=${avail} swap_used=${SP_SWAP_USED_PCT}%"
}

sp_collect_disks() {
    local blocks_raw="" inodes_raw=""
    if [[ -n "${SP_FIXTURE_DIR}" ]]; then
        [[ -f "${SP_FIXTURE_DIR}/df_blocks.txt" ]] && blocks_raw="$(cat -- "${SP_FIXTURE_DIR}/df_blocks.txt")"
        [[ -f "${SP_FIXTURE_DIR}/df_inodes.txt" ]] && inodes_raw="$(cat -- "${SP_FIXTURE_DIR}/df_inodes.txt")"
    elif command -v df >/dev/null 2>&1; then
        blocks_raw="$(df -P -k -x tmpfs -x devtmpfs -x squashfs -x overlay 2>/dev/null || df -P -k 2>/dev/null || true)"
        inodes_raw="$(df -P -i -x tmpfs -x devtmpfs -x squashfs -x overlay 2>/dev/null || df -P -i 2>/dev/null || true)"
    fi

    if [[ -z "${blocks_raw}" ]]; then
        sp_add_check "disk_usage" "skip" "n/a" "warn>=${SP_DISK_WARN}%,crit>=${SP_DISK_CRIT}%" "df block output unavailable"
    else
        local disk_worst="ok" max_pct=0 max_mount="/"
        local line_idx=0 fs total used avail pct mount st
        while IFS= read -r line || [[ -n "${line}" ]]; do
            line="${line%$'\r'}"
            line_idx=$((line_idx + 1))
            (( line_idx == 1 )) && continue
            [[ -z "${line}" ]] && continue
            read -r fs total used avail pct mount <<< "${line}"
            [[ -z "${mount:-}" ]] && continue
            local pct_num="${pct%\%}"
            sp_is_uint "${pct_num}" || continue
            st="$(sp_eval_ge "${pct_num}" "${SP_DISK_WARN}" "${SP_DISK_CRIT}")"
            SP_DISKS+=("blocks|${fs}|${mount}|${used}|${total}|${pct_num}|${st}")
            if (( pct_num >= max_pct )); then
                max_pct="${pct_num}"
                max_mount="${mount}"
            fi
            if (( $(sp_status_rank "${st}") > $(sp_status_rank "${disk_worst}") )); then
                disk_worst="${st}"
            fi
        done <<< "${blocks_raw}"
        sp_add_check "disk_usage" "${disk_worst}" "${max_pct}%" "warn>=${SP_DISK_WARN}%,crit>=${SP_DISK_CRIT}%" "highest=${max_mount} (${max_pct}%)"
    fi

    if [[ -z "${inodes_raw}" ]]; then
        sp_add_check "inode_usage" "skip" "n/a" "warn>=${SP_INODE_WARN}%,crit>=${SP_INODE_CRIT}%" "df inode output unavailable"
    else
        local inode_worst="ok" max_ipct=0 max_imount="/"
        local iline_idx=0 ifs itotal iused _iavail ipct imount ist
        while IFS= read -r line || [[ -n "${line}" ]]; do
            line="${line%$'\r'}"
            iline_idx=$((iline_idx + 1))
            (( iline_idx == 1 )) && continue
            [[ -z "${line}" ]] && continue
            read -r ifs itotal iused _iavail ipct imount <<< "${line}"
            [[ -z "${imount:-}" || "${ipct}" == "-" ]] && continue
            local ipct_num="${ipct%\%}"
            sp_is_uint "${ipct_num}" || continue
            ist="$(sp_eval_ge "${ipct_num}" "${SP_INODE_WARN}" "${SP_INODE_CRIT}")"
            SP_DISKS+=("inodes|${ifs}|${imount}|${iused}|${itotal}|${ipct_num}|${ist}")
            if (( ipct_num >= max_ipct )); then
                max_ipct="${ipct_num}"
                max_imount="${imount}"
            fi
            if (( $(sp_status_rank "${ist}") > $(sp_status_rank "${inode_worst}") )); then
                inode_worst="${ist}"
            fi
        done <<< "${inodes_raw}"
        sp_add_check "inode_usage" "${inode_worst}" "${max_ipct}%" "warn>=${SP_INODE_WARN}%,crit>=${SP_INODE_CRIT}%" "highest=${max_imount} (${max_ipct}%)"
    fi
}

sp_collect_systemd() {
    local units_raw=""
    if [[ -n "${SP_FIXTURE_DIR}" ]]; then
        if [[ -f "${SP_FIXTURE_DIR}/SYSTEMD_ABSENT" || ! -f "${SP_FIXTURE_DIR}/systemctl_failed.txt" ]]; then
            SP_SYSTEMD_STATE="absent"
            sp_add_check "systemd_failed" "skip" "n/a" "0 failed" "systemd absent or fixture omitted"
            return 0
        fi
        units_raw="$(cat -- "${SP_FIXTURE_DIR}/systemctl_failed.txt")"
    else
        if ! command -v systemctl >/dev/null 2>&1 || [[ ! -d /run/systemd/system ]]; then
            SP_SYSTEMD_STATE="absent"
            sp_add_check "systemd_failed" "skip" "n/a" "0 failed" "systemd not detected on this host"
            return 0
        fi
        units_raw="$(systemctl --failed --no-legend --plain 2>/dev/null || true)"
    fi

    SP_SYSTEMD_STATE="checked"
    local line unit
    while IFS= read -r line || [[ -n "${line}" ]]; do
        line="${line%$'\r'}"
        line="${line#"${line%%[![:space:]]*}"}"
        [[ -z "${line}" ]] && continue
        unit="${line%% *}"
        [[ -n "${unit}" ]] && SP_FAILED_UNITS+=("${unit}")
    done <<< "${units_raw}"

    local count="${#SP_FAILED_UNITS[@]}"
    if (( count > 0 )); then
        sp_add_check "systemd_failed" "critical" "${count}" "0 failed" "${count} failed systemd unit(s)"
    else
        sp_add_check "systemd_failed" "ok" "0" "0 failed" "no failed systemd units"
    fi
}

sp_collect_zombies() {
    local ps_raw=""
    if [[ -n "${SP_FIXTURE_DIR}" ]]; then
        if [[ ! -f "${SP_FIXTURE_DIR}/ps.txt" ]]; then
            sp_add_check "zombie_processes" "skip" "n/a" "warn>=${SP_ZOMBIE_WARN},crit>=${SP_ZOMBIE_CRIT}" "ps fixture omitted"
            return 0
        fi
        ps_raw="$(cat -- "${SP_FIXTURE_DIR}/ps.txt")"
    elif command -v ps >/dev/null 2>&1; then
        ps_raw="$(ps -eo stat=,pid=,comm= 2>/dev/null || true)"
    else
        sp_add_check "zombie_processes" "skip" "n/a" "warn>=${SP_ZOMBIE_WARN},crit>=${SP_ZOMBIE_CRIT}" "ps command unavailable"
        return 0
    fi

    local count=0 line stat
    while IFS= read -r line || [[ -n "${line}" ]]; do
        line="${line%$'\r'}"
        line="${line#"${line%%[![:space:]]*}"}"
        [[ -z "${line}" ]] && continue
        stat="${line%% *}"
        if [[ "${stat}" == Z* ]]; then
            count=$((count + 1))
        fi
    done <<< "${ps_raw}"

    SP_ZOMBIE_COUNT="${count}"
    local st
    st="$(sp_eval_ge "${count}" "${SP_ZOMBIE_WARN}" "${SP_ZOMBIE_CRIT}")"
    sp_add_check "zombie_processes" "${st}" "${count}" "warn>=${SP_ZOMBIE_WARN},crit>=${SP_ZOMBIE_CRIT}" "${count} zombie process(es)"
}

sp_collect_sockets() {
    local sock_raw="" source_tool="ss"
    if [[ -n "${SP_FIXTURE_DIR}" ]]; then
        if [[ ! -f "${SP_FIXTURE_DIR}/ss.txt" ]]; then
            sp_add_check "listening_sockets" "skip" "n/a" "info" "ss fixture omitted"
            return 0
        fi
        sock_raw="$(cat -- "${SP_FIXTURE_DIR}/ss.txt")"
    elif command -v ss >/dev/null 2>&1; then
        sock_raw="$(ss -tuln 2>/dev/null || true)"
    elif command -v netstat >/dev/null 2>&1; then
        source_tool="netstat"
        sock_raw="$(netstat -tuln 2>/dev/null || true)"
    else
        sp_add_check "listening_sockets" "skip" "n/a" "info" "neither ss nor netstat available"
        return 0
    fi

    local line proto state local_addr
    while IFS= read -r line || [[ -n "${line}" ]]; do
        line="${line%$'\r'}"
        [[ -z "${line}" ]] && continue
        [[ "${line}" == Netid* || "${line}" == Active* || "${line}" == Proto* ]] && continue
        if [[ "${source_tool}" == "ss" ]]; then
            read -r proto state _ _ local_addr _ <<< "${line}"
            [[ -z "${local_addr:-}" ]] && continue
            if [[ "${state}" == "LISTEN" || "${state}" == "UNCONN" ]]; then
                SP_SOCKETS+=("${proto}|${state}|${local_addr}")
            fi
        else
            read -r proto _ _ local_addr _ state <<< "${line}"
            [[ -z "${local_addr:-}" ]] && continue
            if [[ "${state:-}" == "LISTEN" || "${proto}" == udp* ]]; then
                SP_SOCKETS+=("${proto}|${state:-UNCONN}|${local_addr}")
            fi
        fi
    done <<< "${sock_raw}"

    sp_add_check "listening_sockets" "ok" "${#SP_SOCKETS[@]}" "info" "${#SP_SOCKETS[@]} listening socket(s) via ${source_tool}"
}

sp_collect_certs() {
    if [[ ${#SP_CERT_TARGETS[@]} -eq 0 ]]; then
        return 0
    fi

    local cert_worst="ok"
    local target
    for target in "${SP_CERT_TARGETS[@]}"; do
        local host="${target%:*}"
        local port="${target##*:}"
        if [[ "${target}" != *:* || -z "${host}" || -z "${port}" ]] || ! sp_is_uint "${port}"; then
            SP_CERTS+=("${target}|-1|critical|invalid host:port format")
            cert_worst="critical"
            continue
        fi

        if [[ -n "${SP_FIXTURE_DIR}" ]]; then
            local found=0 line ftarget fdays fsubj
            if [[ -f "${SP_FIXTURE_DIR}/certs.txt" ]]; then
                while IFS= read -r line || [[ -n "${line}" ]]; do
                    line="${line%$'\r'}"
                    [[ -z "${line}" || "${line}" == \#* ]] && continue
                    IFS='|' read -r ftarget fdays fsubj <<< "${line}"
                    if [[ "${ftarget}" == "${target}" ]]; then
                        found=1
                        if [[ "${fdays}" =~ ^-?[0-9]+$ ]]; then
                            local cst
                            cst="$(sp_eval_le_int "${fdays}" "${SP_CERT_WARN_DAYS}" "${SP_CERT_CRIT_DAYS}")"
                            SP_CERTS+=("${target}|${fdays}|${cst}|${fsubj:-fixture}")
                            if (( $(sp_status_rank "${cst}") > $(sp_status_rank "${cert_worst}") )); then
                                cert_worst="${cst}"
                            fi
                        else
                            SP_CERTS+=("${target}|-1|critical|invalid fixture days")
                            cert_worst="critical"
                        fi
                        break
                    fi
                done < "${SP_FIXTURE_DIR}/certs.txt"
            fi
            if (( found == 0 )); then
                SP_CERTS+=("${target}|-1|critical|certificate fixture missing")
                cert_worst="critical"
            fi
            continue
        fi

        if ! command -v openssl >/dev/null 2>&1; then
            SP_CERTS+=("${target}|-1|skip|openssl not installed")
            continue
        fi

        local enddate_line=""
        enddate_line="$(echo | openssl s_client -servername "${host}" -connect "${host}:${port}" 2>/dev/null \
            | openssl x509 -noout -enddate 2>/dev/null || true)"
        if [[ -z "${enddate_line}" ]]; then
            SP_CERTS+=("${target}|-1|critical|failed to retrieve TLS certificate")
            cert_worst="critical"
            continue
        fi

        local not_after="${enddate_line#notAfter=}"
        local exp_epoch now_epoch days_left cst
        if exp_epoch="$(date -u -d "${not_after}" +%s 2>/dev/null)"; then
            now_epoch="$(date -u +%s)"
            days_left=$(((exp_epoch - now_epoch) / 86400))
            cst="$(sp_eval_le_int "${days_left}" "${SP_CERT_WARN_DAYS}" "${SP_CERT_CRIT_DAYS}")"
            SP_CERTS+=("${target}|${days_left}|${cst}|expires ${not_after}")
            if (( $(sp_status_rank "${cst}") > $(sp_status_rank "${cert_worst}") )); then
                cert_worst="${cst}"
            fi
        else
            SP_CERTS+=("${target}|-1|warn|could not parse certificate date: ${not_after}")
            if (( $(sp_status_rank "warn") > $(sp_status_rank "${cert_worst}") )); then
                cert_worst="warn"
            fi
        fi
    done

    sp_add_check "tls_certificates" "${cert_worst}" "${#SP_CERT_TARGETS[@]}" "warn<=${SP_CERT_WARN_DAYS}d,crit<=${SP_CERT_CRIT_DAYS}d" "checked ${#SP_CERT_TARGETS[@]} TLS endpoint(s)"
}

sp_collect_all() {
    SP_CHECKS=()
    SP_DISKS=()
    SP_FAILED_UNITS=()
    SP_SOCKETS=()
    SP_CERTS=()
    SP_OVERALL_STATUS="ok"

    sp_collect_host
    sp_collect_cpu
    sp_collect_memory
    sp_collect_disks
    sp_collect_systemd
    sp_collect_zombies
    sp_collect_sockets
    sp_collect_certs
}
