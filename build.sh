#!/bin/bash
#
# 产品编译入口。8G 分区、FAT boot/recovery、rootfs/product。
# Rockchip 原脚本仍在 device/rockchip/common/scripts/build.sh，供 make / kconfig 使用。
#
# Examples:
#   ./build.sh all
#   ./build.sh kernel
#   ./build.sh rootfs

set -eE

if [ -z "$BASH_SOURCE" ]; then
	exec bash "$0" "$@"
fi

RK_SDK_DIR="$(cd "$(dirname "$BASH_SOURCE")" && pwd)"
export RK_SDK_DIR

source "$RK_SDK_DIR/scripts/build-env.sh"
source "$RK_SDK_DIR/scripts/build-helper.sh"

usage() {
	cat <<EOF
Usage: $(basename "$0") [targets...]

Board config (device/rockchip):
$(usage_oneline "lunch [defconfig]" "Select board; default unihiker_defconfig")
$(usage_oneline "boardinfo" "Show current board variables")
$(usage_oneline "unihiker_defconfig" "Switch to Unihiker board")
$(usage_oneline "kernel-config" "Boot kernel menuconfig")
$(usage_oneline "kernel-savedefconfig" "Save to device/kernel/config")
$(usage_oneline "kernel-recovery-config" "Recovery kernel menuconfig")
$(usage_oneline "kernel-recovery-savedefconfig" "Save to device/kernel/config_recovery")
$(usage_oneline "gen-recovery-config" "Generate config_recovery from boot config + fragment")
$(usage_oneline "uboot-config" "U-Boot menuconfig")
$(usage_oneline "uboot-savedefconfig" "Save U-Boot .config to device/")

Build targets:
$(usage_oneline "all" "Build loader/kernel/recovery/misc; if base tarball exists, product rootfs and pack, else live-build first")
$(usage_oneline "loader" "U-Boot / MiniLoader / trust")
$(usage_oneline "kernel" "Main kernel + modules + boot.img (FAT)")
$(usage_oneline "recovery" "Recovery kernel + recovery.img")
$(usage_oneline "initramfs" "Pack boot + recovery initramfs images")
$(usage_oneline "initramfs-boot" "Pack boot only: initramfs/ -> initramfs.cpio.gz")
$(usage_oneline "initramfs-recovery" "Pack recovery only: initramfs/+overlay -> initramfs_recovery.cpio.gz")
$(usage_oneline "wifibt" "Rebuild modules into product/modules (kernel target includes this)")
$(usage_oneline "debian" "Stage 1: live-build if no base tarball; skip if present")
$(usage_oneline "rootfs-base" "Generate debian/binary from base tarball (users, network, fonts); no product customization")
$(usage_oneline "rootfs" "If base tarball exists, product stage and pack; else run stage 1 first")
$(usage_oneline "rootfs-upgrade" "Same as rootfs: rebuild from base, product customization, and pack")
$(usage_oneline "misc" "Generate misc.img")
$(usage_oneline "firmware" "Check and collect firmware directory")
$(usage_oneline "updateimg" "Pack output/firmware/update.img")
$(usage_oneline "flash-sdcard <dev>" "PC reader / on-board TF: write scatter images per parameter (no MaskRom SD switch)")

Maintenance:
$(usage_oneline "sync-rkbin" "Sync RK3308 loader/trust binaries from rockchip-linux/rkbin")
$(usage_oneline "mk-ddr-uart0" "Generate uart0 DDR via ddrbin_tool (early ttyS0 log)")
$(usage_oneline "clean" "Clean output directory")
$(usage_oneline "clean-rootfs" "Remove live-build chroot, base tarball, binary/, and rootfs images (next run bootstraps from scratch)")
$(usage_oneline "help" "Show this help")

Config paths:
  $RK_CHIP_DIR
  kernel boot:     $RK_CHIP_DIR/kernel/config
  kernel recovery: $RK_CHIP_DIR/kernel/config_recovery
  u-boot:          $RK_CHIP_DIR/u-boot/config

Output:
  $RK_FIRMWARE_DIR/update.img

EOF
}

trap 'error "Command failed: $BASH_COMMAND"' ERR

kernel_config() {
	"$RK_SCRIPTS_DIR/apply-board-config.sh" kernel
	make -C "$RK_KERNEL_DIR" ARCH=arm64 \
		CROSS_COMPILE="$RK_CROSS_COMPILE" menuconfig
}

kernel_savedefconfig() {
	[ -f "$RK_KERNEL_DIR/.config" ] || fatal "Configure the kernel first"
	mkdir -p "$RK_CHIP_DIR/kernel"
	cp -f "$RK_KERNEL_DIR/.config" "$RK_CHIP_DIR/kernel/config"
	notice "Saved to $RK_CHIP_DIR/kernel/config"
}

kernel_recovery_config() {
	[ -f "$RK_CHIP_DIR/kernel/$RK_KERNEL_RECOVERY_CONFIG_FILE" ] || \
		"$RK_SCRIPTS_DIR/gen-kernel-recovery-config.sh"
	"$RK_SCRIPTS_DIR/apply-board-config.sh" recovery
	make -C "$RK_KERNEL_DIR" ARCH=arm64 \
		CROSS_COMPILE="$RK_CROSS_COMPILE" menuconfig
}

kernel_recovery_savedefconfig() {
	[ -f "$RK_KERNEL_DIR/.config" ] || fatal "Configure the recovery kernel first"
	mkdir -p "$RK_CHIP_DIR/kernel"
	cp -f "$RK_KERNEL_DIR/.config" \
		"$RK_CHIP_DIR/$RK_KERNEL_RECOVERY_CONFIG_FILE"
	"$RK_SCRIPTS_DIR/apply-board-config.sh" restore-boot
	notice "Saved to $RK_CHIP_DIR/$RK_KERNEL_RECOVERY_CONFIG_FILE"
}

uboot_config() {
	"$RK_SCRIPTS_DIR/apply-board-config.sh" uboot
	make -C "$RK_UBOOT_DIR" CROSS_COMPILE="$RK_CROSS_COMPILE" menuconfig
}

uboot_savedefconfig() {
	[ -f "$RK_UBOOT_DIR/.config" ] || fatal "Configure U-Boot first"
	mkdir -p "$RK_CHIP_DIR/u-boot"
	cp -f "$RK_UBOOT_DIR/.config" "$RK_CHIP_DIR/u-boot/config"
	notice "Saved to $RK_CHIP_DIR/u-boot/config"
}

build_all() {
	"$RK_SCRIPTS_DIR/mk-initramfs.sh" all
	"$RK_SCRIPTS_DIR/mk-loader-product.sh"
	# recovery 先编：两者共用一棵内核源码树，boot 最后编，结束时树停在 boot 状态
	"$RK_SCRIPTS_DIR/mk-recovery.sh"
	"$RK_SCRIPTS_DIR/mk-kernel-product.sh"
	"$RK_SCRIPTS_DIR/mk-misc-product.sh"
	"$RK_SCRIPTS_DIR/mk-rootfs-product.sh" pack
	"$RK_SCRIPTS_DIR/mk-firmware-product.sh"
	"$RK_SCRIPTS_DIR/mk-updateimg-product.sh"
	message "=========================================="
	notice "All done! update.img:"
	ls -lh "$RK_FIRMWARE_DIR/update.img"
}

build_clean() {
	rm -rf "$RK_OUTDIR"
	mkdir -p "$RK_FIRMWARE_DIR" "$RK_LOG_DIR"
	init_device_config
	notice "Cleaned $RK_OUTDIR"
}

# 首次使用自动 lunch
if [ ! -f "$RK_BOARD_ENV" ] && [ -d "$RK_CHIPS_DIR/rk3308bs-unihiker" ]; then
	"$RK_SCRIPTS_DIR/mk-config-product.sh" unihiker_defconfig >/dev/null
	source "$RK_BOARD_ENV"
fi

TARGETS="${@:-all}"

for t in $TARGETS; do
	case "$t" in
		help|-h|--help) usage; exit 0 ;;
		lunch|defconfig)
			"$RK_SCRIPTS_DIR/mk-config-product.sh" "${2:-unihiker_defconfig}"
			source "$RK_BOARD_ENV"
			;;
		boardinfo) "$RK_SCRIPTS_DIR/mk-config-product.sh" boardinfo ;;
		kernel-config) kernel_config ;;
		kernel-savedefconfig) kernel_savedefconfig ;;
		kernel-recovery-config) kernel_recovery_config ;;
		kernel-recovery-savedefconfig) kernel_recovery_savedefconfig ;;
		gen-recovery-config) "$RK_SCRIPTS_DIR/gen-kernel-recovery-config.sh" ;;
		uboot-config) uboot_config ;;
		uboot-savedefconfig) uboot_savedefconfig ;;
		all) build_all ;;
		loader) "$RK_SCRIPTS_DIR/mk-loader-product.sh" ;;
		kernel) "$RK_SCRIPTS_DIR/mk-kernel-product.sh" ;;
		recovery) "$RK_SCRIPTS_DIR/mk-recovery.sh" ;;
		initramfs) "$RK_SCRIPTS_DIR/mk-initramfs.sh" all ;;
		initramfs-boot) "$RK_SCRIPTS_DIR/mk-initramfs.sh" boot ;;
		initramfs-recovery) "$RK_SCRIPTS_DIR/mk-initramfs.sh" recovery ;;
		wifibt) "$RK_SCRIPTS_DIR/mk-wifibt-product.sh" ;;
		debian) "$RK_SCRIPTS_DIR/mk-debian-base.sh" ;;
		rootfs-base) "$RK_SCRIPTS_DIR/mk-rootfs-product.sh" base ;;
		rootfs) "$RK_SCRIPTS_DIR/mk-rootfs-product.sh" pack ;;
		rootfs-upgrade) "$RK_SCRIPTS_DIR/mk-rootfs-product.sh" upgrade ;;
		clean-rootfs) "$RK_SCRIPTS_DIR/mk-rootfs-product.sh" clean ;;
		misc) "$RK_SCRIPTS_DIR/mk-misc-product.sh" ;;
		firmware) "$RK_SCRIPTS_DIR/mk-firmware-product.sh" ;;
		updateimg)
			"$RK_SCRIPTS_DIR/mk-firmware-product.sh"
			"$RK_SCRIPTS_DIR/mk-updateimg-product.sh"
			;;
		flash-sdcard)
			# /dev/sdX 是脚本参数，不是下一个 build target；写完即停，避免
			# "Unknown target: /dev/sdc"
			shift
			"$RK_SCRIPTS_DIR/flash-sdcard.sh" "$@"
			break
			;;
		sync-rkbin) "$RK_SCRIPTS_DIR/sync-rkbin-rk3308.sh" ;;
		mk-ddr-uart0) "$RK_SCRIPTS_DIR/mk-ddr-uart0.sh" ;;
		clean) build_clean ;;
		*_defconfig)
			"$RK_SCRIPTS_DIR/mk-config-product.sh" "$t"
			source "$RK_BOARD_ENV"
			;;
		*)
			error "Unknown target: $t"
			usage
			exit 1
			;;
	esac
done
