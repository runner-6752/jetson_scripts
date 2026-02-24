#!/bin/bash

# 1. 获取当前所在目录
CURRENT_PATH="$(pwd)"

# 2. 提示用户输入备份路径（可直接回车）
read -p "请输入备份文件所在路径（直接回车则使用当前路径: $CURRENT_PATH）: " INPUT_PATH

# 3. 如果用户未输入，则使用当前路径
if [ -z "$INPUT_PATH" ]; then
    BACKUP_PATH="$CURRENT_PATH"
    echo "未输入路径，默认使用当前路径：$BACKUP_PATH"
else
    BACKUP_PATH="$INPUT_PATH"
fi

# 检查用户是否输入
if [ ! -d "$BACKUP_PATH" ]; then
    echo "错误：目录 '$BACKUP_PATH' 不存在，请检查路径是否正确。"
    exit 1
fi

# 校验必须文件是否存在
if [ ! -f "$BACKUP_PATH/xorg.conf" ]; then
    echo "错误：在 $BACKUP_PATH 中未找到 xorg.conf"
    exit 1
fi

echo "开始还原 x11vnc + dummy 显示配置..."

# 1. 停止并禁用 systemd 服务
echo "停止 x11vnc systemd 服务..."
sudo systemctl stop x11vnc.service
sudo systemctl disable x11vnc.service

# 2. 删除 systemd 服务文件
if [ -f /etc/systemd/system/x11vnc.service ]; then
    echo "删除 x11vnc.service..."
    sudo rm /etc/systemd/system/x11vnc.service
fi

# # 3. 恢复 xorg.conf 配置
# if [ -s /etc/X11/xorg.conf.backup ]; then
#     echo "检测到 /etc/X11/xorg.conf.backup 存在且非空，正在还原..."
#     sudo mv /etc/X11/xorg.conf.backup /etc/X11/xorg.conf
# else
#     echo "备份文件不存在或为空，改为使用默认模板恢复..."
#     # 从指定路径恢复原始配置，请替换成你实际存放模板的位置
#     sudo cp "$BACKUP_PATH"/xorg.conf /etc/X11/xorg.conf
# fi

# 3. 恢复 xorg.conf 配置
sudo cp "$BACKUP_PATH"/xorg.conf /etc/X11/xorg.conf

# 4. 删除 VNC 密码和目录（可选）
if [ -d /home/nvidia/.vnc ]; then
    echo "删除 VNC 密码文件和配置目录..."
    rm -rf /home/nvidia/.vnc
fi

# 5. 重新加载 systemd 配置
echo "刷新 systemd 守护进程..."
sudo systemctl daemon-reexec
sudo systemctl daemon-reload

echo "还原完成"
