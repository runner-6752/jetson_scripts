#!/bin/bash
sudo apt-get update
sudo apt-get install xserver-xorg-video-dummy
if [ -e /etc/X11/xorg.conf.backup ]; then
	echo "已初始化"
else
	mkdir /home/nvidia/.vnc
	echo 请输入vnc连接密码：
	x11vnc -storepasswd  /home/nvidia/.vnc/passwd

	sudo cp /etc/X11/xorg.conf /etc/X11/xorg.conf.backup
	sudo cp xorg.conf.dummy /etc/X11/xorg.conf
	sudo cp x11vnc.service /etc/systemd/system/
	sudo chmod 644 /etc/systemd/system/x11vnc.service
	sudo systemctl enable x11vnc.service
fi
