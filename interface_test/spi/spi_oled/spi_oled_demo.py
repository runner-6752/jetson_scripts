import time
from pathlib import Path   

from luma.core.interface.serial import spi
from luma.core.render import canvas
from luma.oled.device import ssd1306

# 接J16的SPI0,GPIO接的J16的Pin24

class SysfsGPIO:
    """GPIO adapter for the already-exported Linux gpio304."""

    OUT = "out"
    LOW = 0
    HIGH = 1

    def setup(self, pin, mode):
        path = Path(f"/sys/class/gpio/gpio{pin}/direction")
        path.write_text("low")

    def output(self, pin, value):
        path = Path(f"/sys/class/gpio/gpio{pin}/value")
        path.write_text("1" if value else "0")


display = None

try:
    serial = spi(
        port=0,                  # /dev/spidev0.0
        device=0,
        gpio=SysfsGPIO(),
        gpio_DC=304,             # J16 physical pin 24
        gpio_RST=None,           # Reset circuit is on the OLED board
        bus_speed_hz=1_000_000,
        spi_mode=0,
    )

    display = ssd1306(serial, width=128, height=64)

    with canvas(display) as draw:
        draw.text((10, 25), "Hello, world!", fill="white")

    print("Press Ctrl+C to exit.")

    while True:
        time.sleep(1)

except KeyboardInterrupt:
    pass

finally:
    if display is not None:
        display.cleanup()
