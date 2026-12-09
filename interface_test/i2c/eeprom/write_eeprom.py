#!/usr/bin/env python3

import time
from smbus2 import SMBus, i2c_msg

with SMBus(7) as bus:
    # 从 0x00 开始写入 8 字节：hello,wo
    msg = i2c_msg.write(0x50, [0x00] + list(b"hello,wo"))
    bus.i2c_rdwr(msg)

    # 等待 EEPROM 内部写入完成
    time.sleep(0.01)

    # 从 0x08 开始写入剩余 4 字节：rld!
    msg = i2c_msg.write(0x50, [0x08] + list(b"rld!"))
    bus.i2c_rdwr(msg)

    # 等待最后一次写入完成
    time.sleep(0.01)

print("已写入：hello,world!")
