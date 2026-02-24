#!/usr/bin/env bash
set -euo pipefail

SRC_DEV="/dev/mmcblk0p1"
DST_DISK="/dev/mmcblk1"
DST_PART="${DST_DISK}p1"
EXTLINUX="/boot/extlinux/extlinux.conf"

log(){ echo "[*] $*"; }
die(){ echo "[!] $*" >&2; exit 1; }

need(){ command -v "$1" >/dev/null 2>&1 || die "缺少命令: $1"; }

require() {
  for c in parted partprobe mkfs.ext4 dd fsck e2fsck resize2fs blkid awk sed grep; do need "$c"; done
  [[ $EUID -eq 0 ]] || die "请用 root 运行。"
  [[ -b "$SRC_DEV" ]] || die "找不到 $SRC_DEV"
  [[ -b "$DST_DISK" ]] || die "找不到 $DST_DISK"
  mount | grep -q "^$DST_PART " && die "$DST_PART 已挂载，请先卸载。"
  [[ -f "$EXTLINUX" ]] || die "未找到 $EXTLINUX"
}

partition_and_clone() {
  log "在 $DST_DISK 创建 GPT+主分区 (1MiB~95%)..."
  parted -s "$DST_DISK" mklabel gpt || true
  parted -s "$DST_DISK" mkpart primary ext4 1MiB 95%
  partprobe "$DST_DISK"
  for _ in {1..10}; do [[ -b "$DST_PART" ]] && break; sleep 0.5; done
  [[ -b "$DST_PART" ]] || die "未检测到 $DST_PART"

  log "格式化 $DST_PART 为 ext4（按你的流程保持此步）..."
  mkfs.ext4 -F "$DST_PART"

  log "克隆根分区：$SRC_DEV -> $DST_PART ..."
  dd if="$SRC_DEV" of="$DST_PART" bs=4M status=progress conv=fsync
  sync

  log "fsck + resize2fs ..."
  fsck -f -y "$DST_PART" || true
  e2fsck -f -y "$DST_PART" || true
  resize2fs "$DST_PART"
}

get_partuuid() {
  blkid -s PARTUUID -o value "$DST_PART"
}

patch_extlinux() {
  local partuuid="$1" ts backup_label
  ts=$(date +%Y%m%d-%H%M%S)
  backup_label="backup-${ts}"

  log "备份 extlinux.conf 为 ${EXTLINUX}.bak-${ts}"
  cp -a "$EXTLINUX" "${EXTLINUX}.bak-${ts}"

  log "抽取『LABEL primary』启动块（直到空行或下一个 LABEL）..."
  # 读取 primary 块（含起始LABEL行，遇空行或新LABEL结束）
  primary_block=$(awk '
    BEGIN{cap=0}
    /^[[:space:]]*LABEL[[:space:]]+primary[[:space:]]*$/ {cap=1}
    cap==1 {print; if($0 ~ /^[[:space:]]*$/) {exit}}
    cap==1 && NR>1 && $0 ~ /^[[:space:]]*LABEL[[:space:]]+/ {exit}
  ' "$EXTLINUX")

  [[ -n "${primary_block:-}" ]] || die "未在 $EXTLINUX 中找到 primary 块。"

  log "复制该块为 backup（仅改 LABEL/MENU LABEL，保留原 root=/dev/mmcblk0p1）..."
  backup_block=$(printf "%s\n" "$primary_block" \
    | sed -E "1s/^([[:space:]]*)LABEL[[:space:]]+primary/\\1LABEL ${backup_label}/" \
    | sed -E "s/^([[:space:]]*)MENU[[:space:]]+LABEL.*/\\1MENU LABEL backup kernel (original ${ts})/")

  # 1) 先在原文件末尾追加 backup 块（前后空行分隔）
  {
    echo ""
    echo "# ---- backup of original primary @ ${ts} ----"
    echo "$backup_block"
    echo ""
  } >> "$EXTLINUX"

  log "把原始 primary 块内的 APPEND 行 root= 替换为 PARTUUID=${partuuid} ..."
  # 2) 仅在 primary 块内替换 APPEND 的 root= 字段
  awk -v newroot="root=PARTUUID="newrootpartuuid -v ts="$ts" '
    BEGIN{in=0; done=0}
    {
      if($0 ~ /^[[:space:]]*LABEL[[:space:]]+primary[[:space:]]*$/){in=1}
      else if(in && $0 ~ /^[[:space:]]*LABEL[[:space:]]+/){in=0}
      if(in && $0 ~ /^[[:space:]]*APPEND[[:space:]]+/ && done==0){
        gsub(/root=[^[:space:]]+/, newroot)
        done=1
      }
      print
      if(in && $0 ~ /^[[:space:]]*$/){in=0}  # 空行视为块结束
    }
  ' newrootpartuuid="$partuuid" "$EXTLINUX" > "${EXTLINUX}.new"

  mv "${EXTLINUX}.new" "$EXTLINUX"

  log "extlinux.conf 已写入：primary -> PARTUUID，backup -> 原样保留。"
}

main() {
  require
  partition_and_clone
  PU=$(get_partuuid)
  log "目标分区 PARTUUID = $PU"
  patch_extlinux "$PU"
  log "完成 ✅ 现在可用 primary（新 PARTUUID）或 backup（原始 root=/dev/mmcblk0p1）启动。"
}

main "$@"
