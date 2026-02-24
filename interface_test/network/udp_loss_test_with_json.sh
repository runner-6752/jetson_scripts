#!/bin/bash

# === 参数配置 ===
SERVER_IP=${1:-10.27.133.130}
TEST_TIME=360
TEST_BANDWIDTH="100M"
LOOP_COUNT=12
NET_IFACE="enp3s0"  # 按需修改网口名

# === 工具依赖检测 ===
for cmd in iperf3 ethtool jq; do
    if ! command -v $cmd >/dev/null 2>&1; then
        echo "缺少工具：$cmd，请安装后重试"
        exit 1
    fi
done

# === 检查网口速率 ===
LINK_SPEED=$(ethtool "$NET_IFACE" 2>/dev/null | grep -i "Speed:" | awk '{print $2}' | sed 's/Mb\/s//')
echo "当前网口 $NET_IFACE 速率为 ${LINK_SPEED:-未知} Mbp。"


# === 设置日志目录 ===
SCRIPT_DIR=$(dirname "$(realpath "$0")")
LOG_DIR="$SCRIPT_DIR/logs/$(date +%Y%m%d_%H%M%S)"
mkdir -p "$LOG_DIR"
LOG_FILE="$LOG_DIR/udp_loss_$(date +%Y%m%d_%H%M%S).log"

# === 日志打印函数 ===
log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') $*" | tee -a "$LOG_FILE"
}


# === 开始测试 ===
log "网口 $NET_IFACE 速率为 ${LINK_SPEED} Mbps，开始对 $SERVER_IP 进行 $LOOP_COUNT 轮 UDP 测试..."
TOTAL_LOSS=0

for ((i=1; i<=LOOP_COUNT; i++)); do
    if [ $i -le 10 ]; then
        TEST_BANDWIDTH="$((i * 100))M"
    else
        TEST_BANDWIDTH="1000M"
    fi
    log "第 $i 轮测试中，带宽 $TEST_BANDWIDTH ..."

    RESULT=$(iperf3 -c "$SERVER_IP" -u -b "$TEST_BANDWIDTH" -t "$TEST_TIME" --json)
    echo "$RESULT" > "$LOG_DIR/iperf3_result_round_${i}.json"

    if [ $? -ne 0 ]; then
        log "第 $i 轮测试失败，跳过"
        continue
    fi

    SENT=$(echo "$RESULT" | jq '.end.sum.packets')
    LOST=$(echo "$RESULT" | jq '.end.sum.lost_packets')
    LOSS_RATE=$(echo "scale=2; 100*$LOST/$SENT" | bc)

    log "第 $i 轮：发送 $SENT 包，丢失 $LOST 包，丢包率 ${LOSS_RATE}%"
    TOTAL_LOSS=$(echo "$TOTAL_LOSS + $LOSS_RATE" | bc)
done

AVG_LOSS=$(echo "scale=2; $TOTAL_LOSS/$LOOP_COUNT" | bc)
log "平均丢包率：$AVG_LOSS%（共 $LOOP_COUNT 轮）"

echo "测试日志已保存到：$LOG_FILE"
