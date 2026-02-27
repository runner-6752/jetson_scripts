下面是为你这个脚本 udp_loss_test_with_json.sh 写的一份专业 README，可直接保存为 README.md 使用。

---

UDP Loss Test Script (udp_loss_test_with_json.sh)

A UDP packet loss stress test script based on iperf3, with automatic bandwidth ramp-up, JSON logging, and loss statistics summary.

Designed for:
	•	Network stability validation
	•	NIC stress testing
	•	Burn-in testing
	•	Production network verification
	•	Jetson / embedded system throughput validation

---

📌 Overview

This script:
	•	Performs multiple rounds of UDP tests
	•	Automatically increases bandwidth from 100M → 1000M
	•	Uses iperf3 --json for structured output
	•	Parses packet statistics using jq
	•	Calculates per-round and average packet loss rate
	•	Saves detailed logs and JSON results

---

🔧 Requirements

The following tools must be installed:
	•	iperf3
	•	ethtool
	•	jq
	•	bc

Install on Ubuntu:

sudo apt install iperf3 ethtool jq bc


---
🖥 Test Topology

You must run an iperf3 server on the remote machine first.

On the server:

iperf3 -s -u

On the client (where this script runs):

./udp_loss_test_with_json.sh <server_ip>

If no IP is provided, the default is:

10.27.133.130


⸻

🚀 Usage

Basic usage

chmod +x udp_loss_test_with_json.sh
./udp_loss_test_with_json.sh 192.168.1.100


---

⚙️ Script Parameters (Internal Defaults)

You can modify these in the script:

Parameter	Default	Description
SERVER_IP	10.27.133.130	Target iperf3 server
TEST_TIME	360	Test duration per round (seconds)
LOOP_COUNT	12	Total number of rounds
NET_IFACE	enp3s0	Network interface to check link speed

⚠️ Important:

You may need to change:

NET_IFACE="enp3s0"

to match your actual NIC name (check using ip a).

---

📊 Test Logic

The script runs 12 rounds:

Round	Bandwidth
1	100M
2	200M
3	300M
…	…
10	1000M
11	1000M
12	1000M

Each round:
	•	Runs UDP iperf3 test
	•	Saves full JSON result
	•	Extracts:
	•	Total packets sent
	•	Lost packets
	•	Packet loss rate (%)
	•	Logs results
	•	Computes overall average loss

---

📁 Log Output Structure

Logs are saved under:

./logs/YYYYMMDD_HHMMSS/

Inside the directory:

udp_loss_YYYYMMDD_HHMMSS.log
iperf3_result_round_1.json
iperf3_result_round_2.json
...

This ensures:
	•	Reproducibility
	•	Per-round traceability
	•	Easy post-analysis

---

📈 Example Output

网口 enp3s0 速率为 1000 Mbps
第 1 轮：发送 4500000 包，丢失 0 包，丢包率 0.00%
第 2 轮：发送 9000000 包，丢失 10 包，丢包率 0.01%
...
平均丢包率：0.02%


---

🧪 Typical Use Cases

1️⃣ NIC Burn-in Testing

Run overnight to validate packet loss stability.

2️⃣ Production Validation

Test before shipping network-enabled devices.

3️⃣ Jetson Bring-up

Validate Ethernet performance after:
	•	Kernel upgrade
	•	Driver update
	•	BSP modification
	•	PHY configuration changes

---

⚠️ Notes
	•	Ensure server machine can handle high UDP bandwidth.
	•	Disable power saving if needed.
	•	On embedded systems, consider:

sudo jetson_clocks


	•	Ensure firewall allows UDP traffic.

---

🔍 Troubleshooting

Missing tool error

Install required packages.

---

Test fails immediately

Check:
	•	Server is running
	•	IP reachable
	•	Correct network interface
	•	Firewall rules

---

🧠 Design Philosophy

This script emphasizes:
	•	Structured logging
	•	Automated bandwidth stepping
	•	Quantitative loss measurement
	•	Minimal manual intervention
	•	Suitable for automated validation pipelines
