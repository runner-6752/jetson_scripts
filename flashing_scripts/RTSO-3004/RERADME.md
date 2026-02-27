## 目录结构
```
/home/nvidia/auto/
├── flash_jetson_with_beep.sh
├── auto_flash.conf
├── jetson-auto-flash.service
```


## 使用说明
1. 把脚本，auto_flash.conf复制到同一目录下
2. 配置auto_flash.conf中的内容，设置刷机环境的目录，执行的命令或者脚本。
3. 赋予脚本可执行权限，并使用sudo运行
4. 板子进入烧录模式，上电自动运行


## 启用服务的步骤：
1. 复制 service 文件
sudo cp jetson-auto-flash.service /etc/systemd/system/

2. 重新加载 systemd 配置
sudo systemctl daemon-reexec
sudo systemctl daemon-reload

3. 启用并启动服务
sudo systemctl enable jetson-auto-flash.service
sudo systemctl start jetson-auto-flash.service

4. 查看状态
systemctl status jetson-auto-flash.service
