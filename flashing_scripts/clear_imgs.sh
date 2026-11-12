#!/bin/bash

# 进入到烧录目录
# cd ~/1_flash_system || exit 1

find . -mindepth 4 -maxdepth 4 \
  -type f \
  -path './*/Linux_for_Tegra/bootloader/system.img*' \
  -print -delete
