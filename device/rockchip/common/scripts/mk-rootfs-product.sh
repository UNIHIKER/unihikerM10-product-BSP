#!/bin/bash
# 将 debian-final/binary 打包为 rootfs.img（ext4）

set -e
source "$(dirname "$0")/build-env.sh"
source "$(dirname "$0")/build-helper.sh"

MODE="${1:-pack}"
ROOTFS_DIR="$RK_DEBIAN_DIR/binary"
OUTPUT="$RK_FIRMWARE_DIR/rootfs.img"
BASE_TARBALL="$RK_DEBIAN_DIR/unihiker-bookworm-base-arm64.tar.gz"
LB_DIR="$RK_DEBIAN_DIR/ubuntu-build-service/bookworm-base-arm64"

# 第一阶段只看基础包。binary/ 是产品阶段的工作目录，不拿它判断要不要重做。
if [ "$MODE" != "clean" ]; then
	message "========== Pack Rootfs =========="
fi

rootfs_ready() {
	[ -d "$ROOTFS_DIR/bin" ] && [ -d "$ROOTFS_DIR/etc" ]
}

ensure_base_tarball() {
	if [ -f "$BASE_TARBALL" ]; then
		message "Base tarball exists, skip stage 1: $BASE_TARBALL"
		return 0
	fi
	message "No base tarball; running stage 1 live-build"
	require_cmd sudo
	( cd "$RK_DEBIAN_DIR" && ./mk-base-debian.sh )
	[ -f "$BASE_TARBALL" ] || fatal "Stage 1 finished but $BASE_TARBALL still missing"
}

run_prepare() {
	message "Generate binary/ from base tarball (users, network, libdrm, CJK fonts)"
	require_cmd sudo
	( cd "$RK_DEBIAN_DIR" && ./mk-rootfs-prepare.sh )
	rootfs_ready || fatal "Still no $ROOTFS_DIR after prepare"
}

run_product_upgrade() {
	message "Product customization rootfs/product on binary/..."
	require_cmd sudo
	cd "$RK_BUILD_IMAGE_DIR"
	run_cmd ./make.sh all
}

# 模块在 ./build.sh kernel 时已经编进 product/modules。这里只导入。
import_modules() {
	local src="$RK_BUILD_IMAGE_DIR/modules"
	local dest="$RK_DEBIAN_DIR/binary/usr/lib/modules"
	[ -d "$src" ] || fatal "Missing $src; run ./build.sh kernel first"
	message "Import kernel modules: $src -> $dest"
	sudo mkdir -p "$dest"
	sudo cp -a "$src/." "$dest/"
	# upgrade.sh 里的覆盖会被这次整树拷贝盖掉，导入后再放回产品维护的依赖表
	local name target
	for name in modules.dep modules.dep.bin modules.order; do
		[ -f "$RK_BUILD_IMAGE_DIR/resource/$name" ] || continue
		target=$(find "$dest" -name "$name" -print -quit)
		if [ -n "$target" ]; then
			sudo cp -f "$RK_BUILD_IMAGE_DIR/resource/$name" "$target"
		fi
	done
}

# 板载蓝牙要靠 rtk_hciattach 把 RTL8723DS 挂到 /dev/ttyS4，Debian 包里没有这个工具。
# 和 hci_uart.ko 用同一份 external/rkwifibt 源码，输出放在 output/，不在源码目录留 .o。
install_bt_tools() {
	local src="$RK_SDK_DIR/external/rkwifibt/tools/rtk_hciattach"
	local out="$RK_OUTDIR/rtk_hciattach/rtk_hciattach"
	mkdir -p "$(dirname "$out")"
	message "Building rtk_hciattach: $src"
	"${RK_CROSS_COMPILE}gcc" -O2 -Wall -o "$out" \
		"$src/hciattach.c" "$src/hciattach_rtk.c" \
		"$src/hciattach_h4.c" "$src/rtb_fwc.c" || fatal "rtk_hciattach build failed"
	message "Installing rtk_hciattach -> $ROOTFS_DIR/usr/bin/"
	sudo install -m 0755 "$out" "$ROOTFS_DIR/usr/bin/rtk_hciattach"
}

# 清第一/二阶段产物，下次 ./build.sh debian|rootfs 会重新 bootstrap。
# 不动 overlay/、packages/、product/ 源码。
run_clean() {
	require_cmd sudo
	message "========== Clean Rootfs =========="

	if [ -d "$LB_DIR" ]; then
		message "Cleaning live-build: $LB_DIR"
		( cd "$LB_DIR" && make clean )
	fi

	if [ -d "$ROOTFS_DIR" ]; then
		message "Removing product work dir: $ROOTFS_DIR"
		sudo rm -rf "$ROOTFS_DIR"
	fi

	local f
	for f in \
		"$BASE_TARBALL" \
		"$RK_DEBIAN_DIR"/unihiker-bookworm-*.tar.gz \
		"$RK_DEBIAN_DIR"/unihiker-rootfs.img \
		"$RK_DEBIAN_DIR"/linaro-rootfs.img \
		"$RK_FIRMWARE_DIR"/rootfs.img \
		"$RK_FIRMWARE_DIR"/linaro-rootfs.img
	do
		[ -e "$f" ] || continue
		message "Removing: $f"
		sudo rm -f "$f"
	done

	notice "rootfs cleaned; next ./build.sh debian or rootfs bootstraps from scratch"
	finish_build mk-rootfs-clean
}

case "$MODE" in
	clean)
		run_clean
		exit 0
		;;
	base)
		ensure_base_tarball
		run_prepare
		finish_build mk-rootfs
		exit 0
		;;
	pack|upgrade) ;;
	*)
		echo "Usage: $0 [pack|upgrade|base|clean]"
		echo "  base     - live-build if no base tarball, then generate binary/"
		echo "  pack     - product stage and pack if base exists; else stage 1 first"
		echo "  upgrade  - same as pack"
		echo "  clean    - remove live-build chroot, base tarball, binary/, rootfs images"
		exit 1
		;;
esac

ensure_base_tarball
run_prepare
run_product_upgrade

require_cmd sudo
import_modules
install_bt_tools

ROOTFS_SIZE="$(sudo du -sh "$ROOTFS_DIR" | cut -f1)"
ROOTFS_FILES="$(sudo find "$ROOTFS_DIR" -type f | wc -l)"
notice "rootfs source: $ROOTFS_DIR (${ROOTFS_SIZE}, ~${ROOTFS_FILES} files)"
warning "mkfs.ext4 -d prints Copying files into the device with no progress bar"
warning "Usually 10~40 minutes; try: watch -n5 ls -lh $OUTPUT"

cd "$RK_DEBIAN_DIR"
export TARGET_ROOTFS_DIR=./binary
export ROOTFSIMAGE="$OUTPUT"

run_cmd ./mk-image.sh

# 兼容 mk-image 默认输出 linaro-rootfs.img
LOCAL_IMG="$RK_DEBIAN_DIR/linaro-rootfs.img"
if [ ! -f "$OUTPUT" ] && [ -f "$LOCAL_IMG" ]; then
	message "Copying rootfs image to firmware directory..."
	sudo cp -f "$LOCAL_IMG" "$OUTPUT"
fi

[ -f "$OUTPUT" ] || fatal "rootfs.img generation failed: $OUTPUT"
ln -sf rootfs.img "$RK_FIRMWARE_DIR/linaro-rootfs.img" 2>/dev/null || \
	cp -f "$OUTPUT" "$RK_FIRMWARE_DIR/linaro-rootfs.img"

# 供 updateimg 命名：优先用 rootfs 内 /opt/unihiker/Version
if [ -f "$ROOTFS_DIR/opt/unihiker/Version" ]; then
	sudo cp -f "$ROOTFS_DIR/opt/unihiker/Version" "$RK_FIRMWARE_DIR/Version"
	sudo chmod a+r "$RK_FIRMWARE_DIR/Version" 2>/dev/null || true
	notice "Stamped firmware Version: $(tr -d '[:space:]' < "$RK_FIRMWARE_DIR/Version")"
fi

finish_build mk-rootfs
