#!/bin/bash
# 编译并打包 MiniLoaderAll.bin / uboot.img / trust.img

set -e
source "$(dirname "$0")/build-env.sh"
source "$(dirname "$0")/build-helper.sh"

message "========== Build U-Boot / Loader =========="

if [ ! -x "${RK_CROSS_COMPILE}gcc" ]; then
	fatal "prebuilts toolchain not found: ${RK_CROSS_COMPILE}gcc"
fi
export PATH="$RK_TOOLCHAIN_BIN:$PATH"
notice "Cross toolchain: $(${RK_CROSS_COMPILE}gcc --version | head -1)"

"$RK_SCRIPTS_DIR/apply-board-config.sh" uboot

# uart0 早期 log：有模板则生成；否则可用 rkbin 现成 uart0_m0_emmc_sd
"$RK_SCRIPTS_DIR/mk-ddr-uart0.sh"

cd "$RK_UBOOT_DIR"
export KCFLAGS="${KCFLAGS:--Wno-error}"
export CROSS_COMPILE="$RK_CROSS_COMPILE"

notice "U-Boot: KCFLAGS=\"$KCFLAGS\" ./make.sh ${RK_UBOOT_DEFCONFIG}"
run_cmd ./make.sh "${RK_UBOOT_DEFCONFIG}"

# Loader INI：RK_LOADER_INI（chip）> chip/RK3308MINIALL_UART0.ini > RK3308MINIALL.ini
LOADER_INI="$RK_RKBIN_DIR/RKBOOT/RK3308MINIALL_UART0.ini"
if [ -n "${RK_LOADER_INI:-}" ] && [ -f "$RK_CHIP_DIR/$RK_LOADER_INI" ]; then
	LOADER_INI="$RK_CHIP_DIR/$RK_LOADER_INI"
elif [ -f "$RK_CHIP_DIR/RK3308MINIALL_UART0.ini" ]; then
	LOADER_INI="$RK_CHIP_DIR/RK3308MINIALL_UART0.ini"
elif [ -f "$RK_CHIP_DIR/RK3308MINIALL.ini" ]; then
	LOADER_INI="$RK_CHIP_DIR/RK3308MINIALL.ini"
elif [ -f "$RK_RKBIN_DIR/RKBOOT/RK3308MINIALL.ini" ]; then
	LOADER_INI="$RK_RKBIN_DIR/RKBOOT/RK3308MINIALL.ini"
fi
[ -f "$LOADER_INI" ] || fatal "loader INI not found: $LOADER_INI"
notice "Packing loader: $LOADER_INI"
run_cmd ./make.sh loader "$LOADER_INI"

# 与 INI 的 OUTPUT PATH 一致，避免 u-boot 目录残留多个 loader 时选错
LOADER_BIN=""
_out="$(sed -n 's/^PATH=//p' "$LOADER_INI" 2>/dev/null | tr -d '\r' | head -1)"
[ -n "$_out" ] && [ -f "$_out" ] && LOADER_BIN="$_out"
[ -n "$LOADER_BIN" ] || LOADER_BIN="$(ls -1t rk3308_loader_*.bin 2>/dev/null | head -1)"
[ -n "$LOADER_BIN" ] || fatal "rk3308_loader_*.bin not found; build u-boot successfully first"
notice "Using loader: $LOADER_BIN"

for img in "$LOADER_BIN" uboot.img trust.img; do
	[ -f "$img" ] || fatal "Missing $img"
	cp -f "$img" "$RK_FIRMWARE_DIR/"
done

cp -f "$LOADER_BIN" "$RK_FIRMWARE_DIR/MiniLoaderAll.bin"
ln -sf MiniLoaderAll.bin "$RK_FIRMWARE_DIR/loader.bin" 2>/dev/null || true

"$RK_SCRIPTS_DIR/mk-idbloader.sh"

finish_build mk-loader
