```bash
sudo modprobe option
sudo -s
#RM500U-CN
sudo echo 2c7c 0900 > /sys/bus/usb-serial/drivers/option1/new_id
#RM520N-CN
#sudo echo 2c7c 0801 > /sys/bus/usb-serial/drivers/option1/new_id

1. AT+QCFG="usbnet",1 设置RNDIS方式
echo -e "AT+QCFG=\"usbnet\",1\r\n" > /dev/ttyUSB2

2. AT+QCFG="nat",0 //配置拨号模式为网卡模式
echo -e "AT+QCFG=\"nat\",0\r\n" > /dev/ttyUSB2

3. AT+QCFG="ethernet",1 //启用Ethernet 网卡。
echo -e "AT+QCFG=\"ethernet\",1\r\n" > /dev/ttyUSB2

####################################################
4、断电重启系统，使设置生效（以上可只设置一次）
sudo modprobe option
sudo -s
#RM500U-CN
sudo echo 2c7c 0900 > /sys/bus/usb-serial/drivers/option1/new_id
#RM520N-CN
#sudo echo 2c7c 0801 > /sys/bus/usb-serial/drivers/option1/new_id

5. AT+QNETDEVCTL=1,3,1 开启拨号，并且配置以后自动拨号
echo -e "AT+QNETDEVCTL=1,3,1\r\n" > /dev/ttyUSB2

RM500U-CN 配置ECM模式1，也可以直接支持；NCM模式5，但没有内置cdc_ncm驱动，加载驱动后也可支持；
```
