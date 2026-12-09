#!/bin/bash
# 仅编译 fb_menu；打进 recovery cpio 由 mk-initramfs.sh 负责
set -e
cd "$(dirname "$0")"
make clean
make
echo "built: $(pwd)/fb_menu"
