#!/bin/bash
# 生成 TF/eMMC LBA64 可用的 Rockchip idbloader（ddr + miniloader，rksd 格式）
# 供 MaskRom/Loader 从 SD 冷启动；U-Boot rkimgtest 认 LBA64 魔数 0xFCDC8C3B。
#
# 用法: ./scripts/mk-idbloader.sh
# 由 mk-loader-product.sh / flash-sdcard.sh 调用

set -e
source "$(dirname "$0")/build-env.sh"
source "$(dirname "$0")/build-helper.sh"

message "========== Generate idbloader.img =========="

MKIMAGE="$RK_UBOOT_DIR/tools/mkimage"
if [ ! -x "$MKIMAGE" ]; then
	notice "Building host tool mkimage..."
	run_cmd make -C "$RK_UBOOT_DIR" tools/mkimage
fi

# TF 启动专用 INI（默认 sd+emmc miniloader，与 RK_LOADER_INI / USB 升级链分离）
LOADER_INI=""
if [ -n "${RK_IDBLOADER_INI:-}" ] && [ -f "$RK_CHIP_DIR/$RK_IDBLOADER_INI" ]; then
	LOADER_INI="$RK_CHIP_DIR/$RK_IDBLOADER_INI"
elif [ -f "$RK_CHIP_DIR/RK3308_IDBLOADER_UART0.ini" ]; then
	LOADER_INI="$RK_CHIP_DIR/RK3308_IDBLOADER_UART0.ini"
elif [ -f "$RK_CHIP_DIR/RK3308MINIALL_UART0_SD_EMMC.ini" ]; then
	warning "Using full SD_EMMC INI; if UART shows only DDR V1.26, use RK3308_IDBLOADER_UART0.ini"
	LOADER_INI="$RK_CHIP_DIR/RK3308MINIALL_UART0_SD_EMMC.ini"
fi
[ -n "$LOADER_INI" ] || fatal "TF idbloader INI not found (RK_IDBLOADER_INI or RK3308_IDBLOADER_UART0.ini)"

resolve_rkbin_path() {
	local p="$1"
	if [[ "$p" = /* ]]; then
		echo "$p"
	elif [[ "$p" = ../* ]]; then
		echo "$RK_UBOOT_DIR/$p"
	else
		echo "$RK_RKBIN_DIR/$p"
	fi
}

DDR_REL=$(sed -n 's/^FlashData=//p' "$LOADER_INI" | tr -d '\r' | head -1)
MINI_REL=$(sed -n 's/^FlashBoot=//p' "$LOADER_INI" | tr -d '\r' | head -1)
CHIP_NAME=$(sed -n 's/^NAME=//p' "$LOADER_INI" | tr -d '\r' | head -1)
[ -n "$DDR_REL" ] && [ -n "$MINI_REL" ] || \
	fatal "INI missing FlashData/FlashBoot: $LOADER_INI"

DDR=$(resolve_rkbin_path "$DDR_REL")
MINI=$(resolve_rkbin_path "$MINI_REL")
[ -f "$DDR" ] || fatal "Missing DDR: $DDR"
[ -f "$MINI" ] || fatal "Missing miniloader: $MINI"

# mkimage -n 需匹配 tools/rkcommon.c 中 spl_infos（如 rk3308）
MK_NAME="${CHIP_NAME,,}"
[ -n "$MK_NAME" ] || MK_NAME=rk3308

mkdir -p "$RK_FIRMWARE_DIR"
OUT="$RK_FIRMWARE_DIR/idbloader.img"
TMP="${OUT}.tmp"

notice "INI:       $LOADER_INI"
notice "DDR:       $DDR"
notice "miniloader:$MINI"
notice "Output:    $OUT"

run_cmd "$MKIMAGE" -n "$MK_NAME" -T rksd -d "$DDR" "$TMP"
run_cmd cat "$MINI" >> "$TMP"
run_cmd mv -f "$TMP" "$OUT"

# 校验 rkimgtest 与 Loader 使用的 IDB 魔数（RC4 后首扇区）
MAGIC=$(python3 -c "import struct; print(hex(struct.unpack('<I', open('$OUT','rb').read(4))[0]))")
if [ "$MAGIC" != "0xfcdc8c3b" ]; then
	fatal "idbloader.img bad magic: $MAGIC (expected 0xfcdc8c3b)"
fi

ls -lh "$OUT"
finish_build mk-idbloader
notice "Write this file at LBA64 when flashing TF (flash-sdcard handles it)"
