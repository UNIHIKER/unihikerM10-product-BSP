#!/bin/bash
# Recovery：独立 kernel 配置 + 同一源码树编译（编译后恢复 boot .config）

set -e
source "$(dirname "$0")/build-env.sh"
source "$(dirname "$0")/build-helper.sh"

message "========== Build Recovery (config: $RK_KERNEL_RECOVERY_CONFIG_FILE) =========="

export ARCH=arm64
export CROSS_COMPILE="$RK_CROSS_COMPILE"

"$RK_SCRIPTS_DIR/apply-board-config.sh" recovery

cd "$RK_KERNEL_DIR"

run_cmd make -j"$(kernel_make_jobs)" Image \
	"rockchip/${RK_KERNEL_RECOVERY_DTS}.dtb"

mkdir -p "$RK_OUTDIR/recovery-kernel"
cp -f arch/arm64/boot/Image "$RK_OUTDIR/recovery-kernel/Image_recovery"
cp -f "arch/arm64/boot/dts/rockchip/${RK_KERNEL_RECOVERY_DTS}.dtb" \
	"$RK_OUTDIR/recovery-kernel/"

# 恢复 boot .config，避免污染后续 ./build.sh kernel
"$RK_SCRIPTS_DIR/apply-board-config.sh" restore-boot
message "Restored Boot kernel .config"

"$RK_SCRIPTS_DIR/mk-initramfs.sh" recovery

STAGING="$RK_OUTDIR/recovery-staging"
rm -rf "$STAGING"
mkdir -p "$STAGING"

cp -f "$RK_OUTDIR/recovery-kernel/Image_recovery" "$STAGING/Image_recovery"
cp -f "$RK_OUTDIR/recovery-kernel/${RK_KERNEL_RECOVERY_DTS}.dtb" "$STAGING/"
cp -f "$RK_INITRAMFS_DIR/$RK_INITRAMFS_RECOVERY_IMAGE" "$STAGING/"

"$RK_SCRIPTS_DIR/mk-boot-fat.sh" recovery "$STAGING" \
	"$RK_FIRMWARE_DIR/recovery.img"

finish_build mk-recovery
