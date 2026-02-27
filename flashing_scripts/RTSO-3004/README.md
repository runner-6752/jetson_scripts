## 目录结构
```
/home/nvidia/auto/
├── flash_jetson_with_beep.sh
├── auto_flash.conf
├── start_flash.flag
```


## 使用说明
1. 把脚本，auto_flash.conf复制到同一目录下
2. 配置auto_flash.conf中的内容，设置刷机环境的目录，执行的命令或者脚本。
3. 把start_flash.flag 烧录标志文件复制到/tmp/下
4. 赋予脚本可执行权限，并使用sudo运行
6. 板子进入烧录模式，上电自动运行
   
---

# flash_jetson_with_beep.sh

A small “plug-and-flash” helper for NVIDIA Jetson mass flashing.

This script continuously monitors USB devices for **Jetson Recovery Mode** (NVIDIA vendor ID `0955`).  
When a Jetson is detected, it waits 3 seconds, **beeps**, then automatically runs your flashing command/script.  
It logs everything to a system log file and also writes a per-run summary.

---

## ✨ Features

- 🔎 Auto-detects Jetson in Recovery Mode via `lsusb` (Vendor ID `0955`)
- 🚀 Auto-runs your flash command/script once per plug-in event
- 🔔 Beep notifications:
  - short beep: device detected, flashing will start
  - multiple fast beeps: flash success
  - long beep: flash failed
- 🧾 Logging:
  - full log: `/var/log/jetson-flash/flash.log`
  - summary log: `./flash_summary.log` (in the directory where you run this script)
- 🛑 “Start/Stop switch” via a flag file: `/tmp/start_flash.flag`
  - if missing → script exits immediately

---

## ✅ Requirements

### OS / Tools
- Linux host that can flash Jetson (JetPack/L4T `Linux_for_Tegra` environment as needed)
- `bash`
- `usbutils` (for `lsusb`)
- `beep` + kernel module `pcspkr` (for sound alerts)
- `sudo` access

### Assumptions in the script
- It triggers beeps using: `runuser -l nvidia -c "beep ..."`
  - Your host should have a user named **`nvidia`**
  - If not, modify those `runuser` lines to your username (or run `beep` directly)

---

## 📁 Files

- `flash_jetson_with_beep-V1.6.sh` — the main watcher script
- `auto_flash.conf` — **required**, stored in the **same directory** as this script

> The script will try to fix Windows line endings in `auto_flash.conf` using `dos2unix`, or a `sed` fallback.

---

## ⚙️ Configuration (`auto_flash.conf`)

Create `auto_flash.conf` next to the script.

There are **two modes**:

### 1) `script` mode (recommended)
You provide a directory and a flash script name. The script will run:
`cd "$SCRIPT_DIR" && sudo ./$FLASH_SCRIPT`

**Example:**
```bash
# auto_flash.conf

# Enable/disable debug prints (1 = on, 0 = off)
debug=1

# Mode: script | command
flash_mode="script"

# Where your flashing scripts live (e.g., Linux_for_Tegra or your wrapper scripts directory)
SCRIPT_DIR="/home/nvidia/Linux_for_Tegra"

# The flashing script to execute (must be executable)
FLASH_SCRIPT="rtso-3004-flashonly.sh"

