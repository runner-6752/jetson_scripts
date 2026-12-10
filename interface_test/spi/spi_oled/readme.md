

### 功能说明

1.   在OLED屏幕上显示hello，world；测试spi通讯状况



### py脚本依赖软件

```py
sudo apt update
sudo apt install spi-tools
sudo apt install python3-pip python3-venv
python3 -m venv ~/venvs/spi
source ~/venvs/spi/bin/activate
```



```py
python -m pip install wheel luma.oled spidev Jetson.GPIO

# if downloading is slowly, please switch the source to tsinghua or others.
python -m pip install spidev -i https://pypi.tuna.tsinghua.edu.cn/simple

# To check the configuration:
python -m pip config list

# To remove the saved mirror setting:
python -m pip config --site unset global.index-url
```



```sh

# 查看spi设备信息

sudo spi-config -d /dev/spidev0.0 -q
/dev/spidev0.0: mode=0, lsb=0, bits=8, speed=50000000, spiready=0

echo 304 | sudo tee /sys/class/gpio/export
ls -l /sys/class/gpio/gpio304/
```



### 执行脚本

```bash
sudo ~/venvs/spi/bin/python3 ./spi_oled_demo.py
Press Ctrl+C to exit.
```


<img src="./assets/result.jpg" alt="result" style="zoom:50%;" />

