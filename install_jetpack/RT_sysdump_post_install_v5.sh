#!/usr/bin/env bash
set -euo pipefail

# ==========================================================
# RT_sysdump_post_install.sh
# Detect system info and interface status (internal format aligned)
# ==========================================================

readonly APP_NAME="RT_sysdump_post_install.sh"
readonly USB_MOUNT_HINT="/media/nvidia/TRANSFER"
readonly LOG_ROOT_USB="${USB_MOUNT_HINT}/0-sysdump_logs"
readonly LOG_ROOT_FALLBACK="/tmp/sysdump_logs"

LOG_TIME=""

APPLICANTS=(
    金萍
    蔚承光
    符莹
    罗军
    张哲
    朱林
    姚瑶
    迟兴旺
    周琳
    张东辉
    陈涛
    王丹妮
    "其他(手动输入)"
)

# --------------------------
# Formatting helpers
# --------------------------
# now_ts() { date '+%F %T'; }
# now_filets() { date '+%Y%m%d_%H%M%S'; }

init_log_time() {

    local pc_ip="192.168.2.163"
    local pc_user="nvidia"
    local time_file="/media/nvidia/TRANSFER/rt_last_time"

    block "LOG TIME"

    #-------------------------------------------------
    # 优先：从 Ubuntu PC 获取时间
    #-------------------------------------------------
    if ping -c1 -W1 "$pc_ip" >/dev/null 2>&1; then

        log_i "Ubuntu PC reachable."

        LOG_TIME="$(
            ssh \
                -o ConnectTimeout=2 \
                -o BatchMode=yes \
                ${pc_user}@${pc_ip} \
                "date '+%F %T'" \
                2>/dev/null
        )"

        LOG_TIME="$(trim "$LOG_TIME")"

        if date -d "$LOG_TIME" >/dev/null 2>&1; then

            log_i "Log Time: ${LOG_TIME}"

            printf '%s\n' "$LOG_TIME" >"$time_file"

            return
        fi
    fi

    #-------------------------------------------------
    # 网络不通
    #-------------------------------------------------

    log_i "Ubuntu PC unreachable."

    if [[ -f "$time_file" ]]; then

        LOG_TIME="$(head -n1 "$time_file")"
        LOG_TIME="$(trim "$LOG_TIME")"

        if date -d "$LOG_TIME" >/dev/null 2>&1; then
            log_i "Use cached log time: ${LOG_TIME}"
            return
        fi
    fi

    #-------------------------------------------------
    # 最后兜底
    #-------------------------------------------------

    LOG_TIME="$(date '+%F %T')"

    log_i "Fallback to Jetson time: ${LOG_TIME}"
}

now_ts() {
    date -d "$LOG_TIME" '+%F %T'
}

now_filets() {
    date -d "$LOG_TIME" '+%Y%m%d_%H%M%S'
}

sep() { echo "===================================================================="; }
subsep() { echo "--------------------------------------------------------------------"; }

log_i() { echo "[$(now_ts)] $*"; }

red_warn() {
  # Red warning on terminal; keeps readable text if color is unsupported.
  printf '\033[31m[ERROR] %s\033[0m\n' "$*" >&2
}

block() { # block "TITLE"
  echo
  echo "=== $1 ==="
  subsep
}

# --------------------------
# Utility
# --------------------------
trim() {
  local s="$*"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

sanitize_name() { # sanitize_name <raw-string>
  local s
  s="$(trim "$*")"
  s="${s// /_}"
  # Keep common safe filename chars; replace others with underscore.
  s="$(printf '%s' "$s" | tr -cs 'A-Za-z0-9._+-' '_')"
  s="${s##_}"
  s="${s%%_}"
  printf '%s' "${s:-unknown}"
}

require_value() { # require_value <value> <display-name>
  local value name
  value="$(trim "$1")"
  name="$2"

  if [[ -z "$value" ]]; then
    red_warn "${name} 不能为空，已退出。"
    exit 2
  fi
}

prompt_if_empty() { # prompt_if_empty <current-value> <prompt-text>
  local current prompt_text input=""
  current="$(trim "$1")"
  prompt_text="$2"

  if [[ -n "$current" ]]; then
    printf '%s' "$current"
    return 0
  fi

  read -r -p "${prompt_text}: " input || true
  printf '%s' "$(trim "$input")"
}

validate_product_model() { # validate_product_model <model>
  local model
  model="$(trim "$1")"
  model="${model%/}"
  model="${model^^}"

  require_value "$model" "产品型号"

  if [[ "$model" =~ ^[0-9]+$ ]]; then
    red_warn "产品型号不能为纯数字：${model}"
    red_warn "正确格式示例：RTSO-3004、RTSS-X304"
    exit 2
  fi

  if [[ ! "$model" =~ ^(RTSO|RTSS|RTST)- ]]; then
    red_warn "产品型号格式错误：${model}"
    red_warn "产品型号必须以 RTSO- 或 RTSS- 开头。"
    exit 2
  fi

  printf '%s' "$model"
}

get_product_model() { # get_product_model <cli-value> <log-root>
  local current log_root input=""
  current="$(trim "$1")"
  log_root="$2"

  if [[ -n "$current" ]]; then
    validate_product_model "$current"
    return 0
  fi

  mkdir -p "$log_root"

  # 临时进入日志根目录，使 readline 的 Tab 补全显示已有产品型号目录。
  pushd "$log_root" >/dev/null || {
    red_warn "无法进入日志目录：${log_root}"
    exit 2
  }

  read -e -r -p "请输入产品型号（支持 Tab 补全）: " input || true
  popd >/dev/null || true

  validate_product_model "$input"
}

get_applicant() { # get_applicant <current-value>

    local applicant
    applicant="$(trim "$1")"

    # 命令行已经指定 --applicant
    if [[ -n "$applicant" ]]; then
        printf '%s' "$applicant"
        return 0
    fi

    # # 先让用户自由输入
    # read -r -p "请输入烧录申请人(直接回车可选择): " applicant
    # applicant="$(trim "$applicant")"

    # # 输入了就直接返回
    # if [[ -n "$applicant" ]]; then
    #     printf '%s' "$applicant"
    #     return 0
    # fi

    echo >&2
    echo "请选择申请人：" >&2

    PS3="请输入序号："

    select applicant in ${APPLICANTS[@]}; do
        # 输入非法序号检测
        if [[ -z "$applicant" ]]; then
            red_warn "请输入正确的序号。"
            continue
        fi
        
        # 最后一项：其他
        if [[ "$applicant" == "其他(手动输入)" ]]; then
            read -r -p "请输入申请人：" applicant
            applicant="$(trim "$applicant")"

            [[ -z "$applicant" ]] && continue
        fi

        break        

      done

    printf '%s' "$applicant"
}

pick_log_root() {
  if [[ -d "$USB_MOUNT_HINT" ]]; then
    mkdir -p "$LOG_ROOT_USB"
    echo "$LOG_ROOT_USB"
  else
    mkdir -p "$LOG_ROOT_FALLBACK"
    echo "$LOG_ROOT_FALLBACK"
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
dump_header() { # dump_header SN BOARD CUSTOMER APPLICANT TICKET
  local sn="$1" board="$2" customer="$3" applicant="$4" ticket="$5"

  sep
  echo "${APP_NAME}  |  READ-ONLY INFO DUMP"
  sep
  echo "SN                : ${sn}"
  echo "PRODUCT MODEL     : ${board}"
  echo "CUSTOMER          : ${customer:-N/A}"
  echo "FLASH APPLICANT   : ${applicant:-N/A}"
  echo "TICKET/WO         : ${ticket:-N/A}"
  echo "HOSTNAME          : $(get_hostname)"
  echo "DATE              : $(now_ts)"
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
    echo "[ip -detail link show]"
    ip -detail link show 2>/dev/null || true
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

can_configure() {
  local iface

  block "CAN CONFIGURE"


  for iface in can0 can1 can2 can3; do
    if ! ip link show "$iface" >/dev/null 2>&1; then
      log_i "WARN: ${iface} 不存在，跳过配置"
      continue
    fi

    ip link set "$iface" down 2>/dev/null || true

    if ip link set "$iface" up type can bitrate 500000 ; then
      log_i "${iface} 配置成功，bitrate=500000"
    else
      log_i "WARN: ${iface} 配置失败"
    fi
  done
}

dump_pkg_hint() {
  block "PKG HINT (NO INSTALL)"
  log_i "NOTE: Only displaying package status. No install actions performed."
  dpkg -l 2>/dev/null | grep -iE 'nvidia-jetpack|jetpack|nvidia-l4t' || true

  log_i "Checking nvidia-jetpack Info..."
  apt-cache policy nvidia-jetpack 2>/dev/null || true

  log_i "Checking held packages..."
  apt-mark showhold
}

dump_footer() {
  echo
  sep
  log_i "DONE. Log saved as ${log_file}."
  sep
}

# --------------------------
# CLI
# --------------------------
usage() {
  cat <<'USAGE_EOF'
RT_sysdump_post_install.sh  (read-only)

Usage:
  ./RT_sysdump_post_install.sh
  ./RT_sysdump_post_install.sh --sn <SN> --board <MODEL> [--applicant <NAME>]
  ./RT_sysdump_post_install.sh --sn <SN> --board <MODEL> [--applicant <NAME>] [--customer <NAME>] [--ticket <WO>]
  ./RT_sysdump_post_install.sh --sn <SN> --board <MODEL> --no-pkg
  ./RT_sysdump_post_install.sh --sn <SN> --board <MODEL> --conn "<nmcli-connection-name>"

Required:
  --sn <SN>             Board serial number, e.g. RTSSX304-2026-0001
  --board       Product model, e.g. RTSS-X304 / RTSO-3004 / RTSO-4006

Optional:
  --applicant <NAME>    Flash request applicant; used in log filename if provided
  --operator <NAME>     Alias of --applicant, kept for old usage compatibility
  --customer <NAME>     Customer name
  --ticket <WO>         Ticket / Work order
  --conn <NAME>         Force a NetworkManager active connection name
  --no-pkg              Skip package hint section
  -h, --help            Help

Log rule:
  Root dir : /media/nvidia/TRANSFER/0-sysdump_logs/<PRODUCT_MODEL>/
  Fallback : /tmp/sysdump_logs/<PRODUCT_MODEL>/ if /media/nvidia/TRANSFER does not exist
  Filename : <YYYYMMDD_HHMMSS>_<SN>[_<APPLICANT>].log

Notes:
- No installation, no IP configuration, no system changes.
- SN and product model are mandatory. Empty input will exit with red warning.
USAGE_EOF
}

main() {
  local sn=""
  local board=""
  local customer=""
  local applicant=""
  local ticket=""
  local conn=""
  local skip_pkg="false"

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --sn) sn="${2:-}"; shift 2;;
      --board) board="${2:-}"; shift 2;;
      --customer) customer="${2:-}"; shift 2;;
      --applicant|--operator) applicant="${2:-}"; shift 2;;
      --ticket) ticket="${2:-}"; shift 2;;
      --conn) conn="${2:-}"; shift 2;;
      --no-pkg) skip_pkg="true"; shift 1;;
      -h|--help) usage; exit 0;;
      *) red_warn "Unknown arg: $1"; usage; exit 2;;
    esac
  done

  local log_root log_dir ts log_file safe_board safe_sn filename

  log_root="$(pick_log_root)"

  sn="$(prompt_if_empty "$sn" "请输入载板 SN 序列号，必填")"
  require_value "$sn" "载板 SN 序列号"

  board="$(get_product_model "$board" "$log_root")"

  # applicant="$(prompt_if_empty "$applicant" "请输入烧录申请人，可选，直接回车跳过")"
  applicant="$(get_applicant "$applicant")"
  
  ts="$(now_filets)"

  safe_board="$(sanitize_name "$board")"
  safe_sn="$(sanitize_name "$sn")"
  # safe_applicant="$(sanitize_name "$applicant")"

  log_dir="${log_root}/${safe_board}"
  mkdir -p "$log_dir"

  if [[ -n "$(trim "$applicant")" ]]; then
    filename="${ts}_${safe_sn}_${applicant}.log"
  else
    filename="${ts}_${safe_sn}.log"
  fi
  log_file="${log_dir}/${filename}"

  exec > >(tee -a "$log_file") 2>&1

  dump_header "$sn" "$board" "$customer" "$applicant" "$ticket"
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
  can_configure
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
