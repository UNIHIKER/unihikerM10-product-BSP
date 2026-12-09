#!/bin/bash
# RK3308BS SDK 环境变量（由产品脚本 source）
# 脚本都在 device/rockchip/common/scripts。仓库根的 scripts 是指向这个目录的链接。

_script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_walk="$_script_dir"
RK_SDK_DIR=""
while [ "$_walk" != "/" ]; do
	if [ -f "$_walk/device/rockchip/common/scripts/build.sh" ]; then
		RK_SDK_DIR="$_walk"
		break
	fi
	_walk="$(dirname "$_walk")"
done
if [ -z "$RK_SDK_DIR" ]; then
	echo "Cannot find SDK root (no device/rockchip/common/scripts/build.sh above $_script_dir)" >&2
	return 1
fi

export RK_SDK_DIR
export RK_SCRIPTS_DIR="$_script_dir"
# 统一 apt/pip 镜像：RK_MIRROR=official|aliyun|tuna|ustc
# shellcheck source=/dev/null
source "$_script_dir/mirror-env.sh"
unset _script_dir _walk
export RK_DEVICE_DIR="$RK_SDK_DIR/device/rockchip"
export RK_CHIPS_DIR="$RK_DEVICE_DIR/.chips"
# 产品板级固定在 rk3308bs-unihiker。Rockchip 的 scripts/build.sh 用 device/rockchip/.chip 选择板级，互不覆盖。
export RK_CHIP_DIR="$RK_DEVICE_DIR/.chips/rk3308bs-unihiker"
export RK_OUTDIR="$RK_SDK_DIR/output"
export RK_FIRMWARE_DIR="$RK_OUTDIR/firmware"
export RK_LOG_DIR="$RK_OUTDIR/log"
export RK_DEFCONFIG_LINK="$RK_OUTDIR/defconfig"
export RK_BOARD_ENV="$RK_OUTDIR/board.env"

# 子仓库路径（与创客工程同名：u-boot / kernel）
export RK_UBOOT_DIR="$RK_SDK_DIR/u-boot"
export RK_KERNEL_DIR="$RK_SDK_DIR/kernel"
# recovery 与 boot 共用同一 kernel 树（不再使用 kernel-6.1_recovery）
export RK_KERNEL_RECOVERY_DIR="$RK_KERNEL_DIR"
export RK_RKBIN_DIR="$RK_SDK_DIR/rkbin"
# rootfs：debian=基础 Debian12；product=产品定制（原 buildBaseImage）
export RK_DEBIAN_DIR="$RK_SDK_DIR/rootfs/debian"
export RK_BUILD_IMAGE_DIR="$RK_SDK_DIR/rootfs/product"
export RK_INITRAMFS_DIR="$RK_SDK_DIR/initramfs/mk"
export RK_BUILDROOT_DIR="$RK_SDK_DIR/initramfs/buildroot"
export RK_INITRAMFS_BOOT_DIR_NAME="${RK_INITRAMFS_BOOT_DIR:-initramfs}"
export RK_INITRAMFS_BOOT_IMAGE="${RK_INITRAMFS_BOOT_IMAGE:-initramfs.cpio.gz}"
export RK_INITRAMFS_RECOVERY_DIR_NAME="${RK_INITRAMFS_RECOVERY_DIR:-initramfs_recovery}"
export RK_INITRAMFS_RECOVERY_IMAGE="${RK_INITRAMFS_RECOVERY_IMAGE:-initramfs_recovery.cpio.gz}"
export RK_PACK_TOOL_DIR="$RK_SDK_DIR/tools/linux/Linux_Pack_Firmware/rockdev"
export RK_ROCKDEV_DIR="$RK_SDK_DIR/rockdev"

# u-boot 期望同级 ../rkbin、../prebuilts（均为真实目录）
link_sdk_path() {
	local name="$1" target="$2"
	if [ ! -e "$RK_SDK_DIR/$name" ]; then
		ln -sfn "$target" "$RK_SDK_DIR/$name"
	fi
}

# 工具链
export RK_TOOLCHAIN_BIN="$RK_SDK_DIR/prebuilts/gcc/linux-x86/aarch64/gcc-arm-10.3-2021.07-x86_64-aarch64-none-linux-gnu/bin"
export RK_CROSS_COMPILE="$RK_TOOLCHAIN_BIN/aarch64-none-linux-gnu-"
export ARCH=arm64
export PATH="$RK_TOOLCHAIN_BIN:$PATH"

# 加载 device 板级配置（若已 lunch）
load_board_env() {
	[ -f "$RK_BOARD_ENV" ] && source "$RK_BOARD_ENV"
	# board.env 里 RK_KERNEL_JOBS= 空行会导致 make -j 无并行数
	[ -n "${RK_KERNEL_JOBS:-}" ] || RK_KERNEL_JOBS=$(nproc)
	export RK_KERNEL_JOBS
}

# 默认板级（未 lunch 时）
export RK_CHIP_FAMILY="${RK_CHIP_FAMILY:-rk3308bs}"
export RK_CHIP="${RK_CHIP:-rk3308bs}"
export RK_BOARD="${RK_BOARD:-unihiker}"
export RK_DEFCONFIG="${RK_DEFCONFIG:-unihiker_defconfig}"

export RK_UBOOT_USE_DEVICE_CONFIG="${RK_UBOOT_USE_DEVICE_CONFIG:-n}"
export RK_UBOOT_CONFIG_FILE="${RK_UBOOT_CONFIG_FILE:-u-boot/config}"
export RK_UBOOT_DEFCONFIG="${RK_UBOOT_DEFCONFIG:-evb-rk3308}"
export RK_UBOOT_BOARD="${RK_UBOOT_BOARD:-}"
export RK_LOADER_INI="${RK_LOADER_INI:-RK3308MINIALL_UART0.ini}"
export RK_IDBLOADER_INI="${RK_IDBLOADER_INI:-RK3308_IDBLOADER_UART0.ini}"

export RK_KERNEL_USE_DEVICE_CONFIG="${RK_KERNEL_USE_DEVICE_CONFIG:-y}"
export RK_KERNEL_CONFIG_FILE="${RK_KERNEL_CONFIG_FILE:-kernel/config}"
export RK_KERNEL_DEFCONFIG="${RK_KERNEL_DEFCONFIG:-rk3308_linux_defconfig}"
export RK_KERNEL_CFG_FRAGMENTS="${RK_KERNEL_CFG_FRAGMENTS:-}"
export RK_KERNEL_DTS="${RK_KERNEL_DTS:-rk3308bs-unihikerM10}"
export RK_KERNEL_RECOVERY_USE_DEVICE_CONFIG="${RK_KERNEL_RECOVERY_USE_DEVICE_CONFIG:-y}"
export RK_KERNEL_RECOVERY_CONFIG_FILE="${RK_KERNEL_RECOVERY_CONFIG_FILE:-kernel/config_recovery}"
export RK_KERNEL_RECOVERY_FRAGMENTS="${RK_KERNEL_RECOVERY_FRAGMENTS:-kernel/recovery.fragment.config}"
export RK_KERNEL_RECOVERY_DTS="${RK_KERNEL_RECOVERY_DTS:-rk3308bs-unihikerM10-recovery}"
export RK_KERNEL_JOBS="${RK_KERNEL_JOBS:-$(nproc)}"

export RK_PARAMETER_FILE="${RK_PARAMETER_FILE:-parameter-8G.txt}"
export RK_PACKAGE_FILE="${RK_PACKAGE_FILE:-package-file}"
export RK_BOOT_IMG_SIZE_MB="${RK_BOOT_IMG_SIZE_MB:-112}"
export RK_RECOVERY_IMG_SIZE_MB="${RK_RECOVERY_IMG_SIZE_MB:-21}"

# 初始化 .chip 链接与 board.env
init_device_config() {
	mkdir -p "$RK_OUTDIR" "$RK_FIRMWARE_DIR" "$RK_LOG_DIR"

	if [ ! -e "$RK_CHIP_DIR" ]; then
		local default_chip="$RK_CHIPS_DIR/rk3308bs-unihiker"
		if [ -d "$default_chip" ]; then
			ln -sfn "$default_chip" "$RK_CHIP_DIR"
		fi
	fi

	if [ ! -f "$RK_BOARD_ENV" ] && [ -f "$RK_CHIP_DIR/${RK_DEFCONFIG}" ]; then
		ln -sfn "$RK_CHIP_DIR/${RK_DEFCONFIG}" "$RK_DEFCONFIG_LINK" 2>/dev/null || true
		grep -E '^[A-Za-z_][A-Za-z0-9_]*=' "$RK_CHIP_DIR/${RK_DEFCONFIG}" \
			| grep -v '^#' > "$RK_BOARD_ENV"
	elif [ -f "$RK_CHIP_DIR/${RK_DEFCONFIG}" ] && \
		[ "$RK_CHIP_DIR/${RK_DEFCONFIG}" -nt "$RK_BOARD_ENV" ]; then
		# defconfig 更新后重新生成 board.env
		grep -E '^[A-Za-z_][A-Za-z0-9_]*=' "$RK_CHIP_DIR/${RK_DEFCONFIG}" \
			| grep -v '^#' > "$RK_BOARD_ENV"
	fi

	load_board_env

	# 固件路径指向 device
	if [ -f "$RK_CHIP_DIR/$RK_PARAMETER_FILE" ]; then
		export RK_PARAMETER_SRC="$RK_CHIP_DIR/$RK_PARAMETER_FILE"
	fi
}

init_device_config

# 兼容旧习惯：Image -> output/firmware（rockdev/ 现为真实仓库目录，不再覆盖）
if [ ! -e "$RK_SDK_DIR/Image" ] || [ -L "$RK_SDK_DIR/Image" ]; then
	rm -f "$RK_SDK_DIR/Image"
	ln -sfn "$RK_FIRMWARE_DIR" "$RK_SDK_DIR/Image"
fi
