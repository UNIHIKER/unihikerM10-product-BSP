#!/bin/bash
# 打包 update.img（Rockchip 升级固件）

set -e
source "$(dirname "$0")/build-env.sh"
source "$(dirname "$0")/build-helper.sh"

message "========== Pack update.img =========="

if [ ! -f "$RK_FIRMWARE_DIR/parameter.txt" ]; then
	"$RK_SCRIPTS_DIR/mk-firmware-product.sh"
fi

# 检查 rootfs.img 是否超过 parameter 中 rootfs 分区大小
if [ -f "$RK_FIRMWARE_DIR/parameter.txt" ] && [ -f "$RK_FIRMWARE_DIR/rootfs.img" ]; then
	ROOTFS_PART_SEC=$(grep -oE '0x[0-9A-Fa-f]+@0x[0-9A-Fa-f]+\(rootfs\)' \
		"$RK_FIRMWARE_DIR/parameter.txt" | head -1 | cut -d@ -f1)
	if [ -n "$ROOTFS_PART_SEC" ]; then
		PART_BYTES=$((ROOTFS_PART_SEC * 512))
		IMG_BYTES=$(stat -c%s "$RK_FIRMWARE_DIR/rootfs.img")
		if [ "$IMG_BYTES" -gt "$PART_BYTES" ]; then
			fatal "rootfs.img ($(numfmt --to=iec $IMG_BYTES)) exceeds parameter rootfs partition size ($(numfmt --to=iec $PART_BYTES)); enlarge rootfs in parameter or shrink rootfs.img"
		fi
	fi
fi

PACK_DIR="$RK_OUTDIR/update-pack"
IMAGE_DIR="$PACK_DIR/Image"
rm -rf "$PACK_DIR"
mkdir -p "$IMAGE_DIR"

# 散镜与 package-file 同目录；MiniLoaderAll.bin 由 mk-loader.sh 在本 SDK 内打包
for f in MiniLoaderAll.bin uboot.img trust.img misc.img recovery.img boot.img rootfs.img parameter.txt; do
	[ -f "$RK_FIRMWARE_DIR/$f" ] || fatal "Missing $f"
	ln -sf "$RK_FIRMWARE_DIR/$f" "$PACK_DIR/$f"
	# rkImageMaker 与 RKAF 使用同一份 loader
	[ "$f" = "MiniLoaderAll.bin" ] && \
		ln -sf "$RK_FIRMWARE_DIR/$f" "$IMAGE_DIR/MiniLoaderAll.bin"
done

if [ -f "$RK_CHIP_DIR/$RK_PACKAGE_FILE" ]; then
	cp -f "$RK_CHIP_DIR/$RK_PACKAGE_FILE" "$PACK_DIR/package-file"
else
	cat > "$PACK_DIR/package-file" <<'EOF'
# NAME	PATH
package-file	package-file
parameter	parameter.txt
bootloader	MiniLoaderAll.bin
uboot	uboot.img
trust	trust.img
misc	misc.img
recovery	recovery.img
boot	boot.img
rootfs	rootfs.img
EOF
fi

cd "$PACK_DIR"
require_cmd "$RK_PACK_TOOL_DIR/afptool" "$RK_PACK_TOOL_DIR/rkImageMaker"

AFPTOOL="$RK_PACK_TOOL_DIR/afptool"
RKIMGMK="$RK_PACK_TOOL_DIR/rkImageMaker"

# afptool 先打出一份完整包，rkImageMaker 再整份读出并写到最终文件。
# 两份都落在同一块机械盘上时，边读边写会把速度压到顺序带宽的一小半。
# 优先顺序：RK_UPDATE_TMPDIR（可选高速盘）> /dev/shm（内存够）> 打包目录（落盘）。
# 不写死盘符，也不修改全局 /dev/shm 大小。
MID_IMG="$IMAGE_DIR/update.img"
ROOTFS_BYTES=$(stat -c%s "$RK_FIRMWARE_DIR/rootfs.img")
NEED_BYTES=$((ROOTFS_BYTES + 512 * 1024 * 1024))
NEED_H=$(numfmt --to=iec "$NEED_BYTES" 2>/dev/null || echo "$NEED_BYTES")
ROOTFS_H=$(numfmt --to=iec "$ROOTFS_BYTES" 2>/dev/null || echo "$ROOTFS_BYTES")
notice "Pack estimate: rootfs.img=$ROOTFS_H, intermediate need≈$NEED_H (rootfs + 512MiB headroom)"

MID_CLEANUP=""
pick_mid_dir() {
	local dir="$1" label="$2" avail
	[ -d "$dir" ] || return 1
	avail=$(df -B1 --output=avail "$dir" 2>/dev/null | tail -1)
	avail=${avail:-0}
	if [ "$avail" -gt "$NEED_BYTES" ]; then
		MID_IMG="$dir/rk3308-update-$$.img"
		MID_CLEANUP="$MID_IMG"
		rm -f "$MID_IMG"
		notice "Intermediate package: $MID_IMG ($label; avail=$(numfmt --to=iec "$avail" 2>/dev/null || echo "$avail"))"
		return 0
	fi
	notice "Skip $label ($dir): avail=$(numfmt --to=iec "$avail" 2>/dev/null || echo "$avail") < need≈$NEED_H"
	return 1
}

if [ -n "${RK_UPDATE_TMPDIR:-}" ]; then
	pick_mid_dir "$RK_UPDATE_TMPDIR" "RK_UPDATE_TMPDIR" || true
fi
if [ -z "$MID_CLEANUP" ]; then
	pick_mid_dir /dev/shm "tmpfs /dev/shm" || true
fi
if [ -z "$MID_CLEANUP" ]; then
	notice "Intermediate package on disk: $MID_IMG (fallback; slower if same spindle as firmware)"
fi
cleanup_mid() {
	if [ -n "$MID_CLEANUP" ]; then
		rm -f -- "$MID_CLEANUP"
	fi
}
trap cleanup_mid EXIT

OUT_TMP="$RK_FIRMWARE_DIR/.update.img.packing"
rm -f "$OUT_TMP"
run_cmd "$AFPTOOL" -pack ./ "$MID_IMG"
run_cmd "$RKIMGMK" -RK3308 "$IMAGE_DIR/MiniLoaderAll.bin" \
	"$MID_IMG" "$OUT_TMP" -os_type:androidos
cleanup_mid
trap - EXIT

# 版本号以 rootfs 写入的 /opt/unihiker/Version 为准（rootfs 阶段会戳到 firmware/Version）
resolve_product_version() {
	local f v
	for f in \
		"$RK_FIRMWARE_DIR/Version" \
		"$RK_SDK_DIR/rootfs/debian/binary/opt/unihiker/Version"
	do
		[ -f "$f" ] || continue
		v=$(tr -d '[:space:]' < "$f")
		[ -n "$v" ] || continue
		# 文件名安全：仅保留常见版本字符
		v=$(printf '%s' "$v" | tr -cd 'A-Za-z0-9._+-')
		[ -n "$v" ] && { printf '%s\n' "$v"; return 0; }
	done
	printf 'unknown\n'
}

PRODUCT_VER="$(resolve_product_version)"
IMG_MD5=$(md5sum "$OUT_TMP" | awk '{print $1}')
FINAL_NAME="unihiker_${PRODUCT_VER}.md5.${IMG_MD5}.img"
FINAL_PATH="$RK_FIRMWARE_DIR/$FINAL_NAME"

# 去掉同目录旧的版本化包，避免多次打包占满磁盘；保留其它散镜
find "$RK_FIRMWARE_DIR" -maxdepth 1 -type f -name 'unihiker_*.md5.*.img' -print -delete 2>/dev/null || true
rm -f "$RK_FIRMWARE_DIR/update.img"
mv -f "$OUT_TMP" "$FINAL_PATH"
ln -sfn "$FINAL_NAME" "$RK_FIRMWARE_DIR/update.img"

mkdir -p "$RK_SDK_DIR/rockdev/image/update"
ln -sfn "$FINAL_PATH" "$RK_SDK_DIR/rockdev/image/update/update.img"
ln -sfn "$FINAL_PATH" "$RK_SDK_DIR/rockdev/image/update/$FINAL_NAME"

notice "Firmware image: $FINAL_PATH"
notice "Also linked as: $RK_FIRMWARE_DIR/update.img -> $FINAL_NAME"
ls -lh "$FINAL_PATH" "$RK_FIRMWARE_DIR/update.img"

finish_build mk-updateimg
