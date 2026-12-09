#!/bin/bash
# 将 device 目录中的 kernel / u-boot 配置应用到源码树

set -e
source "$(dirname "$0")/build-env.sh"
source "$(dirname "$0")/build-helper.sh"

_kmake() {
	make -C "$RK_KERNEL_DIR" ARCH=arm64 CROSS_COMPILE="$RK_CROSS_COMPILE" "$@"
}

# 配置片段：支持 kernel/xxx.config 或仅文件名
_chip_fragment_path() {
	local frag="$1"
	if [ -f "$(chip_config_path "$frag")" ]; then
		chip_config_path "$frag"
	elif [ -f "$(chip_config_path "kernel/$frag")" ]; then
		chip_config_path "kernel/$frag"
	else
		return 1
	fi
}

# 板级 DTS：chip/kernel/*.dts → 内核 dts/rockchip/（以 chip 为准）
apply_kernel_dts() {
	local dts_dir dst name
	dts_dir="$(chip_config_path "kernel")"
	dst="$RK_KERNEL_DIR/arch/arm64/boot/dts/rockchip"
	[ -d "$dts_dir" ] || return 0

	for name in ${RK_KERNEL_DTS} ${RK_KERNEL_RECOVERY_DTS}; do
		[ -n "$name" ] || continue
		if [ -f "$dts_dir/${name}.dts" ]; then
			message "Sync board DTS: kernel/${name}.dts"
			cp -f "$dts_dir/${name}.dts" "$dst/${name}.dts"
		fi
	done
}

apply_kernel_config_boot() {
	local boot_cfg
	boot_cfg="$(chip_config_path "$RK_KERNEL_CONFIG_FILE")"

	apply_kernel_dts

	if [ "$RK_KERNEL_USE_DEVICE_CONFIG" = "y" ] && [ -f "$boot_cfg" ]; then
		message "Apply Boot kernel config: $RK_KERNEL_CONFIG_FILE"
		cp -f "$boot_cfg" "$RK_KERNEL_DIR/.config"
		_kmake olddefconfig
		return 0
	fi

	message "Using Boot defconfig: $RK_KERNEL_DEFCONFIG"
	local defcfg
	defcfg="$(chip_config_path "kernel/$RK_KERNEL_DEFCONFIG")"
	if [ -f "$defcfg" ]; then
		cp -f "$defcfg" \
			"$RK_KERNEL_DIR/arch/arm64/configs/$RK_KERNEL_DEFCONFIG"
	fi

	_kmake "$RK_KERNEL_DEFCONFIG"

	if [ -n "$RK_KERNEL_CFG_FRAGMENTS" ]; then
		for frag in $RK_KERNEL_CFG_FRAGMENTS; do
			local frag_path
			frag_path="$(_chip_fragment_path "$frag")" || continue
			message "Merge Boot kernel fragment: $frag"
			KCONFIG_CONFIG="$RK_KERNEL_DIR/.config" \
				"$RK_KERNEL_DIR/scripts/kconfig/merge_config.sh" \
				-m "$RK_KERNEL_DIR/.config" "$frag_path"
		done
		_kmake olddefconfig
	fi
}

apply_kernel_config_recovery() {
	local recovery_cfg
	recovery_cfg="$(chip_config_path "$RK_KERNEL_RECOVERY_CONFIG_FILE")"

	apply_kernel_dts

	if [ "$RK_KERNEL_RECOVERY_USE_DEVICE_CONFIG" = "y" ] && \
		[ -f "$recovery_cfg" ]; then
		message "Apply Recovery kernel config: $RK_KERNEL_RECOVERY_CONFIG_FILE"
		cp -f "$recovery_cfg" "$RK_KERNEL_DIR/.config"
		_kmake olddefconfig
		return 0
	fi

	message "Generate Recovery config: boot config + recovery.fragment.config"
	local boot_cfg
	boot_cfg="$(chip_config_path "$RK_KERNEL_CONFIG_FILE")"
	[ -f "$boot_cfg" ] || fatal "Missing boot config $boot_cfg"
	cp -f "$boot_cfg" "$RK_KERNEL_DIR/.config"

	local frag_path
	frag_path="$(_chip_fragment_path "$RK_KERNEL_RECOVERY_FRAGMENTS")" || true
	if [ -n "$frag_path" ] && [ -f "$frag_path" ]; then
		KCONFIG_CONFIG="$RK_KERNEL_DIR/.config" \
			"$RK_KERNEL_DIR/scripts/kconfig/merge_config.sh" \
			-m "$RK_KERNEL_DIR/.config" "$frag_path"
	fi
	_kmake olddefconfig
}

restore_kernel_config_boot() {
	local boot_cfg
	boot_cfg="$(chip_config_path "$RK_KERNEL_CONFIG_FILE")"
	if [ -f "$boot_cfg" ]; then
		cp -f "$boot_cfg" "$RK_KERNEL_DIR/.config"
	fi
}

apply_uboot_config() {
	local uboot_cfg
	uboot_cfg="$(chip_config_path "$RK_UBOOT_CONFIG_FILE")"

	cd "$RK_UBOOT_DIR"

	if [ "$RK_UBOOT_USE_DEVICE_CONFIG" = "y" ] && [ -f "$uboot_cfg" ]; then
		message "Apply U-Boot config: $RK_UBOOT_CONFIG_FILE"
		cp -f "$uboot_cfg" .config
		make CROSS_COMPILE="$RK_CROSS_COMPILE" olddefconfig >/dev/null 2>&1 || true
		return 0
	fi

	message "Using U-Boot defconfig: $RK_UBOOT_DEFCONFIG"
	local defcfg
	defcfg="$(chip_config_path "u-boot/${RK_UBOOT_DEFCONFIG}_defconfig")"
	if [ -f "$defcfg" ]; then
		cp -f "$defcfg" "configs/${RK_UBOOT_DEFCONFIG}_defconfig"
	fi
	make CROSS_COMPILE="$RK_CROSS_COMPILE" "${RK_UBOOT_DEFCONFIG}_defconfig"
}

case "${1:-all}" in
	kernel|boot) apply_kernel_config_boot ;;
	recovery)    apply_kernel_config_recovery ;;
	restore-boot) restore_kernel_config_boot ;;
	uboot)       apply_uboot_config ;;
	all)
		apply_kernel_config_boot
		apply_uboot_config
		;;
	*)
		echo "Usage: $0 [kernel|recovery|restore-boot|uboot|all]"
		exit 1
		;;
esac
