#!/bin/bash
# 汇总固件到 output/firmware，并检查分区大小

set -e
source "$(dirname "$0")/build-env.sh"
source "$(dirname "$0")/build-helper.sh"

message "========== Collect firmware =========="

# parameter.txt（优先 device 目录）
if [ -f "$RK_CHIP_DIR/$RK_PARAMETER_FILE" ]; then
	cp -f "$RK_CHIP_DIR/$RK_PARAMETER_FILE" "$RK_FIRMWARE_DIR/parameter.txt"
elif [ -f "$RK_PARAMETER_SRC" ]; then
	cp -f "$RK_PARAMETER_SRC" "$RK_FIRMWARE_DIR/parameter.txt"
else
	warning "Parameter file not found: $RK_PARAMETER_FILE"
fi

REQUIRED="MiniLoaderAll.bin uboot.img trust.img misc.img recovery.img boot.img rootfs.img parameter.txt"
MISSING=""
for f in $REQUIRED; do
	if [ ! -f "$RK_FIRMWARE_DIR/$f" ]; then
		MISSING="$MISSING $f"
	fi
done

if [ -n "$MISSING" ]; then
	error "Firmware incomplete, missing:$MISSING"
	error "Run ./build.sh all or build missing parts separately"
	exit 1
fi

message "Firmware directory: $RK_FIRMWARE_DIR"
ls -lh "$RK_FIRMWARE_DIR"/*.img "$RK_FIRMWARE_DIR"/MiniLoaderAll.bin \
	"$RK_FIRMWARE_DIR"/parameter.txt 2>/dev/null

finish_build mk-firmware
