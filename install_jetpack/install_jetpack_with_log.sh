#!/usr/bin/bash

# Version: V1.1, 1.在on_err函数中添加了错误发生时，日志删除处理; 2.添加了killall和update操作。
# Version: V1.2, 1.当update更新失败导致报错时，删除日志并退出; 2.当系统版本时R38.2.1/0时，装完Jetpack后需要替换Image和extlinux.conf
# Version: V1.3, 针对R39.2.0进行适配，该版本不能直接使用命令后安装


set -Eeuo pipefail

BACKUP_ROOT="/etc/realtimes/backup"
LOG_ROOT="/media/nvidia/TRANSFER/1-jetpack_install_logs/"

# 输出带时间戳的日志
log() {
    printf '[%s] %s\n' "$(date '+%F %T')" "$*"
}

# 发生错误时记录失败位置
on_error() {
    local exit_code=$?
    log "ERROR: 脚本执行失败，退出码=${exit_code}，行号=${BASH_LINENO[0]}，命令：${BASH_COMMAND}"

    # 删除日志文件
    if [[ -n "${LOG_FILE:-}" && -f "${LOG_FILE}" ]]; then
        rm -f "${LOG_FILE}"
        log "删除日志${LOG_FILE}, 退出"
    fi

    exit "${exit_code}"
}
trap on_error ERR

# 必须由 root 执行
if [[ ${EUID} -ne 0 ]]; then
    echo "请使用 root 权限执行：sudo $0" >&2
    exit 1
fi

# 要求输入纯数字 SN
while true; do
    read -r -p "请输入设备 SN 号（仅允许数字）：" SN

    if [[ ${SN} =~ ^[0-9]+$ ]]; then
        break
    fi

    echo "SN 号无效：必须全部为数字，请重新输入。" >&2
done

VERSION_INFO=$(head -n 1 /etc/nv_tegra_release | cut -d ',' -f 1,2)

TIMESTAMP="$(date '+%Y%m%d_%H%M%S')"
BACKUP_DIR="${BACKUP_ROOT}"
LOG_FILE="${LOG_ROOT}/jetpack_install_${SN}_${TIMESTAMP}.log"

mkdir -p "${BACKUP_DIR}" "${LOG_ROOT}"
touch "${LOG_FILE}"
chmod 600 "${LOG_FILE}"

# 后续标准输出和错误输出同时显示并写入日志
exec > >(tee -a "${LOG_FILE}") 2>&1

log "============================================================"
log "系统版本: ${VERSION_INFO}"
log "开始安装 JetPack"
log "SN: ${SN}"
log "日志文件: ${LOG_FILE}"
log "备份目录: ${BACKUP_DIR}"
log "============================================================"

log "[1/5] 备份启动相关文件"

if [[ ! -f /boot/extlinux/extlinux.conf ]]; then
    log "ERROR: 未找到 /boot/extlinux/extlinux.conf"
    exit 1
fi

if [[ ! -f /boot/Image ]]; then
    log "ERROR: 未找到 /boot/Image"
    exit 1
fi

if [[ ! -d /boot/dtb ]]; then
    log "ERROR: 未找到 /boot/dtb 目录"
    exit 1
fi

# 在备份目录中保留原有路径结构
mkdir -p "${BACKUP_DIR}/boot"

cp -a /boot/extlinux "${BACKUP_DIR}/boot/"
cp -a /boot/Image    "${BACKUP_DIR}/boot/"
cp -a /boot/dtb      "${BACKUP_DIR}/boot/"

log "启动文件备份完成"

log "[2/5] 记录安装前的 NVIDIA L4T 软件包版本"
echo "---------------- 安装前：dpkg -l | grep -i nvidia-l4t ----------------"
dpkg -l | grep -i 'nvidia-l4t' || log "未查询到 nvidia-l4t 软件包"

echo "---------------- 安装前：apt-mark showhold ----------------"
apt-mark showhold || true

log "[3/5] 执行 JetPack 安装"
export DEBIAN_FRONTEND=noninteractive

killall -q -9 packagekitd || true

# 安装jetpack，R39.2.0特殊处理
if grep -qE '^# R39 \(release\), REVISION: *2\.0,' /etc/nv_tegra_release; then
    # R39.2.0 版本： 执行脚本安装jetpack
    log "WARNING: 检测到系统版本为R39.2.0, 使用脚本安装jetpack"
    bash ./install-jetpack-keep-bsp.sh
else
    log "系统版本为: ${VERSION_INFO}, 使用命令行安装jetpack"
    apt-get update
    apt-get install -y nvidia-jetpack
fi 
log "JetPack 安装完成"

log "[4/5] 记录安装后的 NVIDIA L4T 软件包版本"
echo "---------------- 安装后：dpkg -l | grep -i nvidia-l4t ----------------"
dpkg -l | grep -i 'nvidia-l4t' || log "未查询到 nvidia-l4t 软件包"

log "[5/5] Hold 所有已安装的 nvidia-l4t-* 软件包"
mapfile -t L4T_PACKAGES < <(
    dpkg-query -W -f='${binary:Package}\t${db:Status-Abbrev}\n' 'nvidia-l4t-*' 2>/dev/null \
        | awk '$2 ~ /^ii/ {print $1}' \
        | sort -u
)

if (( ${#L4T_PACKAGES[@]} == 0 )); then
    log "WARNING: 没有找到可 hold 的已安装 nvidia-l4t-* 软件包"
else
    printf '准备 hold 以下软件包：\n'
    printf '  %s\n' "${L4T_PACKAGES[@]}"
    apt-mark hold "${L4T_PACKAGES[@]}"
fi

echo "---------------- 安装后：apt-mark showhold ----------------"
apt-mark showhold || true

log "============================================================"
log "JetPack 安装及 L4T 软件包 hold 操作完成"
log "SN: ${SN}"
log "备份目录: ${BACKUP_DIR}"

VERSION_INFO=$(head -n 1 /etc/nv_tegra_release)
if grep -qE '^# R38 \(release\), REVISION: *2\.(0|1),' /etc/nv_tegra_release; then
    cp -a "${BACKUP_DIR}/boot/Image"                    /boot/ 
    cp -a "${BACKUP_DIR}/boot/extlinux/extlinux.conf"   /boot/extlinux/

    log "WARNING: 检测到系统版本为R38.2.1/R38.2.0, 还原Image和extlinux.conf"
fi   

log "日志文件: ${LOG_FILE}"
log "============================================================"
