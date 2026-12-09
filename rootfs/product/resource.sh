#!/bin/bash
set -x

mkdir /opt/unihiker/

# SIoT
cp -r resource/SIoT /opt/unihiker/
chmod 777 /opt/unihiker/SIoT/SIoT_unihiker

# deb packages
cp -r /media/deb/out /opt/unihiker/

# pyboardUI
cp -r resource/pyboardUI /opt/unihiker/

# pyboardWeb
cp -r resource/pyboardWeb /opt/unihiker/
# 勿把宿主机/旧环境的 __pycache__（如 cpython-38）打进镜像
find /opt/unihiker/pyboardWeb -type d -name '__pycache__' -exec rm -rf {} + 2>/dev/null || true
find /opt/unihiker/pyboardWeb -name '*.pyc' -delete 2>/dev/null || true

# modules
cp -r /media/modules /lib/

# examples
cp -r /media/resource/examples /opt/unihiker/

# firmware。rtk_hciattach 写死读取 /lib/firmware/rtlbt/，目录名不是内核 btrtl 用的 rtl_bt。
mkdir -p /usr/lib/firmware/rtlbt
cp -a /media/firmware/rtlbt/. /usr/lib/firmware/rtlbt/