#!/bin/bash
# 编译主内核并生成 FAT 格式 boot.img

set -e
source "$(dirname "$0")/build-env.sh"
source "$(dirname "$0")/build-helper.sh"

message "========== Build main kernel =========="

export ARCH=arm64
export CROSS_COMPILE="$RK_CROSS_COMPILE"

"$RK_SCRIPTS_DIR/apply-board-config.sh" kernel

cd "$RK_KERNEL_DIR"

# overlay dtbo 须在内核根目录编译（rockchip/overlay/xxx.dtbo），不可 make -C overlay
OVERLAY_MK="arch/arm64/boot/dts/rockchip/overlay/Makefile"
KERNEL_MAKE_TARGETS=(Image.lz4 "rockchip/${RK_KERNEL_DTS}.dtb")
if [ -f "$OVERLAY_MK" ]; then
	while read -r dtbo; do
		[ -n "$dtbo" ] && KERNEL_MAKE_TARGETS+=("rockchip/overlay/$dtbo")
	done < <(grep -E '^dtb-y\s*\+=' "$OVERLAY_MK" | awk '{print $3}')
fi

run_cmd make -j"$(kernel_make_jobs)" "${KERNEL_MAKE_TARGETS[@]}"

KVER="$(make -s kernelrelease 2>/dev/null || echo 6.1.118)"
STAGING="$RK_OUTDIR/boot-staging"
rm -rf "$STAGING"
mkdir -p "$STAGING/dtb/$KVER/rockchip/overlays"

cp -f arch/arm64/boot/Image "$STAGING/vmlinuz-$KVER"
cp -f "arch/arm64/boot/dts/rockchip/${RK_KERNEL_DTS}.dtb" \
	"$STAGING/dtb/$KVER/rockchip/"
cp -f arch/arm64/boot/dts/rockchip/overlay/*.dtbo \
	"$STAGING/dtb/$KVER/rockchip/overlays/" 2>/dev/null || true

# Boot initramfs（与 recovery 的 initramfs_recovery.cpio.gz 不同）
"$RK_SCRIPTS_DIR/mk-initramfs.sh" boot
cp -f "$RK_INITRAMFS_DIR/$RK_INITRAMFS_BOOT_IMAGE" \
	"$STAGING/$RK_INITRAMFS_BOOT_IMAGE"

# 板级启动脚本：device/.../chip/boot.cmd → boot.scr
BOOT_CMD="$RK_CHIP_DIR/boot.cmd"
[ -f "$BOOT_CMD" ] || fatal "Missing $BOOT_CMD"
cp -f "$BOOT_CMD" "$STAGING/boot.cmd"
if [ -x "$RK_UBOOT_DIR/tools/mkimage" ]; then
	"$RK_UBOOT_DIR/tools/mkimage" -T script -C none \
		-d "$STAGING/boot.cmd" "$STAGING/boot.scr"
elif command -v mkimage >/dev/null; then
	mkimage -T script -C none \
		-d "$STAGING/boot.cmd" "$STAGING/boot.scr"
else
	fatal "mkimage not found; cannot generate boot.scr"
fi

# uEnv.txt
cat > "$STAGING/uEnv.txt" <<EOF
verbosity=7
fdtfile=rockchip/${RK_KERNEL_DTS}.dtb
console=ttyS0,1500000n8
kernelversion=$KVER
initrdimg=$RK_INITRAMFS_BOOT_IMAGE
kernelimg=vmlinuz-$KVER
rootfstype=ext4
overlayfstype=ext4
overlays=
EOF

# resize-all 看到 .fixed 才会跳过 /boot；否则会卸载并尝试重新格式化这个 FAT 分区。
: > "$STAGING/.fixed"

"$RK_SCRIPTS_DIR/mk-boot-fat.sh" boot "$STAGING" "$RK_FIRMWARE_DIR/boot.img"

# 保留内核产物副本
mkdir -p "$RK_OUTDIR/kernel"
cp -f arch/arm64/boot/Image "$RK_OUTDIR/kernel/"
cp -f "arch/arm64/boot/dts/rockchip/${RK_KERNEL_DTS}.dtb" "$RK_OUTDIR/kernel/"

# 内核模块和板级外置驱动在这里编好，放进 product/modules，供 rootfs 导入
"$RK_SCRIPTS_DIR/mk-wifibt-product.sh"

finish_build mk-kernel
