#!/usr/bin/env bash
# Author: 贾林涛(jialintao27@outlook.com)
# Version: V1.6.0
#

# flash_jetson_with_beep.sh
# Usage: chmod +x flash-jetson-with-beep.sh && sudo ./flash-jetson-with-beep.sh
# Monitors NVIDIA Jetson recovery mode via USB and automatically flashes with beep alerts.
#   export SCRIPT_DIR=/path/to/flash/scripts
#   export FLASH_SCRIPT=rtso-3004-flashonly.sh
#   sudo SCRIPT_DIR="$SCRIPT_DIR" FLASH_SCRIPT="$FLASH_SCRIPT" ./flash-jetson-with-beep.sh

# 处理Win-Linux换行问题
if command -v dos2unix &>/dev/null; then
    dos2unix ./auto_flash.conf 2>/dev/null
else
    # 手动清理 '\r' 字符
    sed -i 's/\r//' ./auto_flash.conf
fi

source ./auto_flash.conf

# 生成最终刷机命令
if [ "$flash_mode" = "script" ]; then
  if [ -z "$SCRIPT_DIR" ] || [ -z "$FLASH_SCRIPT" ]; then
    echo "[ERROR] script 模式下 SCRIPT_DIR 或 FLASH_SCRIPT 未设置"
    exit 1
  fi
  FLASH_RUN_CMD="cd \"$SCRIPT_DIR\" && sudo ./$FLASH_SCRIPT"
elif [ "$flash_mode" = "command" ]; then
  if [[ -z "$FLASH_CMD"  && -z "$FLASH_CMD1" && -z "$FLASH_CMD2" ]]; then
    echo "[ERROR] command 模式下 FLASH_CMD 未设置"
    exit 1
  fi
  if [ -f "$SCRIPT_DIR/bootloader/system.img" ]; then
    FLASH_RUN_CMD="cd \"$SCRIPT_DIR\" && $FLASH_CMD2"
  else 
      FLASH_RUN_CMD="cd \"$SCRIPT_DIR\" && $FLASH_CMD1"
  fi
else
  echo "[ERROR] flash_mode 配置错误，应为 script 或 command"
  exit 1
fi

VENDOR_ID="0955"

GREEN="\e[32m"
RESET="\e[0m"
RED="\e[31m"
ORANGE="\e[33m"

start_flag="/tmp/start_flash.flag"
# 设置日志路径
LOG_DIR="/var/log/jetson-flash"
LOG_FILE="${LOG_DIR}/flash.log"

FLASH_SUMMARY_FILE="./flash_summary.log"


# 确保日志目录存在
sudo mkdir -p "$LOG_DIR"
sudo chown "$(whoami)":"$(whoami)" "$LOG_DIR"

# 所有 stdout 和 stderr 输出都写入日志文件，同时保留控制台显示
exec > >(tee -a "$LOG_FILE") 2>&1

# 红色输出函数
function green_echo() {
    echo -e "${GREEN}$1${RESET}"
}

# 红色输出函数
function red_echo() {
    echo -e "${RED}$1${RESET}"
}

# 橙色输出函数
function warn_echo() {
    echo -e "${ORANGE}$1${RESET}"
}

# 检查环境变量是否设置
if [ -z "$SCRIPT_DIR" ]; then
  red_echo "Error: 环境变量 SCRIPT_DIR 未设置。请先在同级目录下创建auto_flash.conf并配置SCRIPT_DIR变量" >&2
  exit 1
fi

if [ -z "$FLASH_RUN_CMD" ]; then
  red_echo "Error: 环境变量 FLASH_SCRIPT 未设置。请先在auto_flash.conf中配置" >&2
  exit 1
fi

[ "$debug" -eq 1 ] && green_echo "烧录路径: ${SCRIPT_DIR}"
[ "$debug" -eq 1 ] && green_echo "烧录模式: ${FLASH_RUN_CMD}"

# 检查 pcspkr 模块是否已加载
if lsmod | grep -q "^pcspkr"; then
    green_echo "pcspkr 模块已加载。"
else
    red_echo "pcspkr 模块未加载，尝试加载中..."
    sudo modprobe pcspkr

    # 再次确认是否加载成功
    if lsmod | grep -q "^pcspkr"; then
        red_echo "pcspkr 模块加载成功。"
    else
        red_echo "pcspkr 模块加载失败，可能系统不支持或未编译此模块。"
    fi
fi


# 验证目录和脚本文件
if [ ! -d "$SCRIPT_DIR" ]; then
  echo "Error: SCRIPT_DIR '$SCRIPT_DIR' 不是有效目录或不存在。" >&2
  exit 1
fi
if [ "$flash_mode" = "script" ]; then
  if [ ! -x "$SCRIPT_DIR/$FLASH_SCRIPT" ]; then
    echo "Error: FLASH_SCRIPT '$FLASH_SCRIPT' 在目录 '$SCRIPT_DIR' 中不存在或不可执行。" >&2
    exit 1
  fi
fi

LAST_DEVICE=""

while true; do
  if [ ! -e  ${start_flag} ]; then 
      red_echo "未检测到start_flash.flag，程序退出";
      exit 1;
  fi

  # 获取当前 Jetson Recovery 设备信息,检测 Jetson 是否进入 Recovery 模式
  CURRENT_DEVICE=$(lsusb | grep "ID ${VENDOR_ID}:" | cut -d' ' -f6)
  if [ -n "$CURRENT_DEVICE" ] && [ "$CURRENT_DEVICE" != "$LAST_DEVICE" ]; then
    LAST_DEVICE="$CURRENT_DEVICE"

    ts=$(date +'%F %T')
    green_echo "[${ts}] 检测到 Jetson 进入 Recovery 模式，3 秒后开始刷机……"
    # 进入模式，短叫一声
    runuser -l nvidia -c "beep -f 1200 -l 500"
    sleep 3

    # 切换到刷机脚本目录
    cd "${SCRIPT_DIR}" || exit 1

    # 执行刷机脚本
    flash_start_time=$(date +%s)

    green_echo "[${ts}] 正在刷机..."
  
    eval "${FLASH_RUN_CMD}"

    if [ $? -eq 0 ]; then
      # 刷机成功，快叫多声
      result="刷机成功"
      runuser -l nvidia -c "beep -f 800 -l 200 -r 8 -d 100"
      green_echo "[${ts}] 刷机完成，等待设备拔出……"
    else
      # 刷机失败，长叫一声
      result="刷机失败"
      runuser -l nvidia -c "beep -f 800 -l 1000"
      red_echo "[${ts}] 刷机失败，请检查日志。"
    fi

    # 计算本轮耗时
    flash_end_time=$(date +%s)
    flash_duration=$((flash_end_time - flash_start_time))  # 秒数
    duration_fmt=$(printf "%02d:%02d:%02d" $((flash_duration/3600)) $((flash_duration%3600/60)) $((flash_duration%60)))

    # 记录刷机信息到日志文件
    {
      echo "[${result}] $(date '+%F %T')"
      echo "耗时：${duration_fmt}"
      echo "模式：${flash_mode}"
      echo "命令：${FLASH_RUN_CMD}"
      echo "---"
      echo "   "
    } >> "./${FLASH_SUMMARY_FILE}"


    # 更新上次设备标识
    LAST_DEVICE="$CURRENT_DEVICE"
  fi 

    # 检测设备拔出，清空标识,避免重复刷同一设备
  if [ -z "$(lsusb | grep "ID ${VENDOR_ID}:")" ] && [ -n "$LAST_DEVICE" ]; then
    ts=$(date +'%F %T')
    warn_echo "[${ts}] 设备已拔出。"
    LAST_DEVICE=""
  fi
  
  [ "$debug" -eq 1 ] && echo "waiting..."
  sleep 1
  
done
