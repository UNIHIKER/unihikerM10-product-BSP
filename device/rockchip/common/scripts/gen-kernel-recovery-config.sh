#!/bin/bash
# 根据 boot 的 kernel/config + recovery.fragment.config 生成 config_recovery

set -e
source "$(dirname "$0")/build-env.sh"
source "$(dirname "$0")/build-helper.sh"

BOOT_CFG="$RK_CHIP_DIR/kernel/config"
FRAG="$RK_CHIP_DIR/kernel/recovery.fragment.config"
OUT="$RK_CHIP_DIR/kernel/config_recovery"

[ -f "$BOOT_CFG" ] || fatal "Missing $BOOT_CFG"
[ -f "$FRAG" ] || fatal "Missing $FRAG"

message "Generating recovery kernel config..."
cp -f "$BOOT_CFG" "$RK_KERNEL_DIR/.config"

if [ -f "$RK_KERNEL_DIR/scripts/kconfig/merge_config.sh" ]; then
	KCONFIG_CONFIG="$RK_KERNEL_DIR/.config" \
		"$RK_KERNEL_DIR/scripts/kconfig/merge_config.sh" \
		-m "$RK_KERNEL_DIR/.config" "$FRAG"
else
	warning "No merge_config.sh; copying boot config only"
fi

make -C "$RK_KERNEL_DIR" ARCH=arm64 \
	CROSS_COMPILE="$RK_CROSS_COMPILE" olddefconfig

cp -f "$RK_KERNEL_DIR/.config" "$OUT"

# 恢复 boot .config 到源码树
"$RK_SCRIPTS_DIR/apply-board-config.sh" restore-boot

notice "Generated: $OUT"
notice "Use ./build.sh kernel-recovery-config then ./build.sh kernel-recovery-savedefconfig"
