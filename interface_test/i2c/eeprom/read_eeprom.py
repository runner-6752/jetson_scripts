#!/usr/bin/env python3
import time
from smbus2 import SMBus, i2c_msg

BUS_NUMBER = 7          # /dev/i2c-7; change as needed
DEVICE_ADDR = 0x50      # eeprom device address 
START_ADDR = 0x00
READ_LENGTH = 12
INTERVAL = 1.0          # seconds between reads


def main():
    with SMBus(BUS_NUMBER) as bus:
        print("Reading EEPROM. Press Ctrl+C to stop.")

        while True:
            try:
                # Set the EEPROM memory pointer, then read 12 bytes.
                write_msg = i2c_msg.write(DEVICE_ADDR, [START_ADDR])
                read_msg = i2c_msg.read(DEVICE_ADDR, READ_LENGTH)
                bus.i2c_rdwr(write_msg, read_msg)

                data = list(read_msg)
                hex_data = " ".join(f"{byte:02X}" for byte in data)
                print(f"{time.strftime('%H:%M:%S')}  {hex_data}",
                      flush=True)

            except OSError as error:
                print(f"I2C error: {error}", flush=True)

            time.sleep(INTERVAL)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("\nStopped.")


