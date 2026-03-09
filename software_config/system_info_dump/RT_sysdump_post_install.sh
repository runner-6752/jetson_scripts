#!/usr/bin/env bash
set -euo pipefail

# ==========================================================
# RT_sysdump_post_install.sh
# Read-only system info dump (internal format aligned)
# No install / No IP config / No system changes
# ==========================================================

readonly APP_NAME="RT_sysdump_post_install"
readonly USB_MOUNT_HINT="/media/nvidia/SX1 16G"
readonly LOG_DIR_USB="${USB_MOUNT_HINT}/sysdump_logs"
readonly LOG_DIR_FALLBACK="/tmp/sysdump_logs"

# --------------------------
# Internal placeholders (edit these)
# --------------------------
# You can either edit here, or pass via CLI arguments.
DEFAULT_SN="SN_XXXXXX"
DEFAULT_BOARD="BOARD_MODEL_XXXX"     # e.g. RTSO-3004 / RTSS-X304 / ...
DEFAULT_CUSTOMER="CUSTOMER_XXXX"
DEFAULT_OPERATOR="OPERATOR_XXXX"
DEFAULT_TICKET="TICKET_XXXX"

# --------------------------
# Formatting helpers
# --------------------------
now_ts() { date '+%F %T'; }
now_filets() { date '+%Y%m%d_%H%M%S'; }

sep() { echo "===================================================================="; }
subsep() { echo "--------------------------------------------------------------------"; }

log_i() { echo "[$(now_ts)] $*"; }

block() { # block "TITLE"
  echo
  echo "=== $1 ==="
  subsep
}

# --------------------------
# Utility
# --------------------------
pick_log_dir() {
  if [[ -d "$USB_MOUNT_HINT" ]]; then
    mkdir -p "$LOG_DIR_USB"
    echo "$LOG_DIR_USB"
  else
    mkdir -p "$LOG_DIR_FALLBACK"
    echo "$LOG_DIR_FALLBACK"
  fi
}

safe_cat() { # safe_cat <file> <hint>
  local f="$1" hint="$2"
  if [[ -f "$f" ]]; then
    cat "$f"
  else
    log_i "WARN: ${hint} (missing: ${f})"
  fi
}

get_hostname() { hostname 2>/dev/null || echo "unknown_host"; }

has_nmcli() { command -v nmcli >/dev/null 2>&1; }

nm_pick_active_conn() {
  has_nmcli || { echo ""; return 0; }

  local c=""
  c="$(nmcli -t -f NAME,TYPE,STATE connection show --active 2>/dev/null \
    | awk -F: '$2=="ethernet" && $3=="activated"{print $1; exit}')"
  [[ -n "$c" ]] && { echo "$c"; return 0; }

  c="$(nmcli -t -f NAME,TYPE,STATE connection show --active 2>/dev/null \
    | awk -F: '$2=="wifi" && $3=="activated"{print $1; exit}')"
  [[ -n "$c" ]] && { echo "$c"; return 0; }

  c="$(nmcli -t -f NAME,STATE connection show --active 2>/dev/null \
    | awk -F: '$2=="activated"{print $1; exit}')"
  echo "${c:-}"
}

# --------------------------
# Dump content (read-only)
# --------------------------
dump_header() { # dump_header SN BOARD CUSTOMER OPERATOR TICKET
  local sn="$1" board="$2" customer="$3" operator="$4" ticket="$5"

  sep
  echo "${APP_NAME}  |  READ-ONLY INFO DUMP"
  sep
  echo "SN            : ${sn}"
  echo "BOARD MODEL   : ${board}"
  echo "CUSTOMER      : ${customer}"
  echo "OPERATOR      : ${operator}"
  echo "TICKET/WO     : ${ticket}"
  echo "HOSTNAME      : $(get_hostname)"
  echo "DATE          : $(now_ts)"
  sep
}

dump_os_time() {
  block "TIME / OS"
  timedatectl 2>/dev/null || true
  lsb_release -a 2>/dev/null || true
  uname -a 2>/dev/null || true
}

dump_jetson_l4t() {
  block "JETSON / L4T"
  safe_cat /etc/nv_tegra_release "Jetson L4T release info not found"
  safe_cat /etc/realtimes/rts-l4t.version "Realtimes L4T version file not found"
}

dump_hw_id() {
  block "HARDWARE ID"
  cat /sys/class/dmi/id/product_name 2>/dev/null || log_i "WARN: product_name not available"
  cat /sys/class/dmi/id/product_serial 2>/dev/null || log_i "WARN: product_serial not available"
  cat /sys/class/dmi/id/chassis_asset_tag 2>/dev/null || log_i "WARN: chassis_asset_tag not available"
}

dump_storage() {
  block "STORAGE"
  lsblk 2>/dev/null || true
  df -hl 2>/dev/null || true
}

dump_network() { # dump_network <conn_name>
  local conn="${1:-}"
  block "NETWORK"
  if has_nmcli; then
    if [[ -n "$conn" ]]; then
      log_i "Active NM connection: ${conn}"
      nmcli connection show "$conn" 2>/dev/null | grep -E 'ipv4\.method|ipv4\.address|ipv4\.gateway|ipv4\.dns' || true
    else
      log_i "WARN: No active NM connection detected"
      nmcli -t -f NAME,TYPE,STATE connection show --active 2>/dev/null || true
    fi
  else
    log_i "WARN: nmcli not found"
  fi

  if command -v ip >/dev/null 2>&1; then
    echo
    echo "[ip addr]"
    ip addr 2>/dev/null || true
    echo
    echo "[ip route]"
    ip route 2>/dev/null || true
  elif command -v ifconfig >/dev/null 2>&1; then
    echo
    echo "[ifconfig]"
    ifconfig 2>/dev/null || true
  else
    log_i "WARN: Neither ip nor ifconfig found"
  fi
}

dump_pkg_hint() {
  block "PKG HINT (NO INSTALL)"
  log_i "NOTE: Only displaying package status. No install actions performed."
  dpkg -l 2>/dev/null | grep -iE 'nvidia-jetpack|jetpack|nvidia-l4t' || true
  apt-cache policy nvidia-jetpack 2>/dev/null || true
}

dump_footer() {
  echo
  sep
  log_i "DONE. Log saved."
  sep
}

# --------------------------
# CLI
# --------------------------
usage() {
  cat <<'EOF'
RT_sysdump_post_install.sh  (read-only)

Usage:
  ./RT_sysdump_post_install.sh
  ./RT_sysdump_post_install.sh --sn <SN> --board <MODEL> --customer <NAME> --operator <NAME> --ticket <WO>
  ./RT_sysdump_post_install.sh --no-pkg
  ./RT_sysdump_post_install.sh --conn "<nmcli-connection-name>"

Options:
  --sn <SN>           Serial number, e.g. RTSSX304-2026-0001
  --board <MODEL>     Board model placeholder, e.g. RTSS-X304 / RTSO-3004
  --customer <NAME>   Customer placeholder
  --operator <NAME>   Operator placeholder
  --ticket <WO>       Ticket / Work order placeholder
  --conn <NAME>       Force a NetworkManager active connection name
  --no-pkg            Skip package hint section
  -h, --help          Help

Notes:
- No installation, no IP configuration, no system changes.
- Log dir: /media/nvidia/SX1 16G/sysdump_logs (if exists) else /tmp/sysdump_logs
EOF
}

main() {
  local sn="$DEFAULT_SN"
  local board="$DEFAULT_BOARD"
  local customer="$DEFAULT_CUSTOMER"
  local operator="$DEFAULT_OPERATOR"
  local ticket="$DEFAULT_TICKET"
  local conn=""
  local skip_pkg="false"

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --sn) sn="${2:-}"; shift 2;;
      --board) board="${2:-}"; shift 2;;
      --customer) customer="${2:-}"; shift 2;;
      --operator) operator="${2:-}"; shift 2;;
      --ticket) ticket="${2:-}"; shift 2;;
      --conn) conn="${2:-}"; shift 2;;
      --no-pkg) skip_pkg="true"; shift 1;;
      -h|--help) usage; exit 0;;
      *) echo "Unknown arg: $1"; usage; exit 2;;
    esac
  done

  local log_dir host ts log_file safe_board safe_sn
  log_dir="$(pick_log_dir)"
  host="$(get_hostname)"
  ts="$(now_filets)"

  # sanitize for filename
  safe_sn="${sn// /_}"
  safe_board="${board// /_}"

  log_file="${log_dir}/${APP_NAME}_${safe_sn}_${safe_board}_${host}_${ts}.log"
  exec > >(tee -a "$log_file") 2>&1

  dump_header "$sn" "$board" "$customer" "$operator" "$ticket"
  log_i "LOG_FILE: ${log_file}"
  log_i "MODE    : READ-ONLY (no install / no IP set)"
  echo

  if [[ -z "$conn" ]]; then
    conn="$(nm_pick_active_conn)"
  fi

  dump_os_time
  dump_jetson_l4t
  dump_hw_id
  dump_storage
  dump_network "$conn"

  if [[ "$skip_pkg" != "true" ]]; then
    dump_pkg_hint
  else
    block "PKG HINT"
    log_i "Skipped (--no-pkg)"
  fi

  dump_footer
}

main "$@"
