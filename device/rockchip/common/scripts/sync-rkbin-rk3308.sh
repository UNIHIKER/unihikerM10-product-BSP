#!/bin/bash
# 从 rockchip-linux/rkbin master 同步 RK3308 loader/trust 二进制与 INI
# 用法: ./scripts/sync-rkbin-rk3308.sh

set -e
source "$(dirname "$0")/build-env.sh"
source "$(dirname "$0")/build-helper.sh"

RKBIN_URL="${RKBIN_URL:-https://raw.githubusercontent.com/rockchip-linux/rkbin/master}"
BIN_DIR="$RK_RKBIN_DIR/bin/rk33"
BOOT_DIR="$RK_RKBIN_DIR/RKBOOT"
TRUST_DIR="$RK_RKBIN_DIR/RKTRUST"

fetch() {
	local rel="$1"
	local dst="$2"
	mkdir -p "$(dirname "$dst")"
	notice "Downloading $rel"
	run_cmd curl -fsSL "$RKBIN_URL/$rel" -o "$dst"
}

message "========== Sync official rkbin (RK3308) =========="

for f in \
	rk3308_ddr_589MHz_uart2_m1_v2.10.bin \
	rk3308_usbplug_v1.43.bin \
	rk3308_miniloader_v1.43.bin \
	rk3308_bl31_v2.27.elf \
	rk3308_bl32_v2.09.bin
do
	fetch "bin/rk33/$f" "$BIN_DIR/$f"
done

for ini in RK3308MINIALL.ini RK3308MINIALL_UART4.ini RK3308MINIALL_WO_FTL.ini; do
	fetch "RKBOOT/$ini" "$BOOT_DIR/$ini"
	# boot_merger 不识别官方 INI 里的 [FLAG]，打包前去掉
	sed -i '/^\[FLAG\]/,/RC4_OFF/d' "$BOOT_DIR/$ini"
done
fetch "RKTRUST/RK3308TRUST.ini" "$TRUST_DIR/RK3308TRUST.ini"

cp -f "$BOOT_DIR/RK3308MINIALL.ini" "$RK_CHIP_DIR/RK3308MINIALL.ini"
cp -f "$RK_CHIP_DIR/RK3308MINIALL_UART0.ini" "$BOOT_DIR/RK3308MINIALL_UART0.ini"

UART0_DDR="$BIN_DIR/rk3308_ddr_589MHz_uart0_m0_v2.06.bin"
if [ ! -f "$UART0_DDR" ]; then
	notice "Official master has no uart0 DDR; trying historical v2.06..."
	if ! curl -fsSL "$RKBIN_URL/bin/rk33/rk3308_ddr_589MHz_uart0_m0_v2.06.bin" -o "$UART0_DDR" 2>/dev/null; then
		fatal "Missing $UART0_DDR (Unihiker needs uart0 early log; keep this file in the SDK)"
	fi
fi

finish_build sync-rkbin-rk3308
