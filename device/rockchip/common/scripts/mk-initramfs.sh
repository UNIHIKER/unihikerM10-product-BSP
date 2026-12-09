#!/bin/bash
# 打包 initramfs：一份公共源 (initramfs/) + recovery-overlay → 两份 cpio
#   boot     -> initramfs.cpio.gz
#   recovery -> 公共源叠 overlay（init/resize2fs/fb_menu）-> initramfs_recovery.cpio.gz

set -e
source "$(dirname "$0")/build-env.sh"
source "$(dirname "$0")/build-helper.sh"

TYPE="${1:-all}"

BOOT_SRC="$RK_INITRAMFS_DIR/$RK_INITRAMFS_BOOT_DIR_NAME"
BOOT_OUT="$RK_INITRAMFS_DIR/$RK_INITRAMFS_BOOT_IMAGE"
RECOVERY_OVERLAY="$RK_INITRAMFS_DIR/recovery-overlay"
RECOVERY_STAGE="$RK_INITRAMFS_DIR/$RK_INITRAMFS_RECOVERY_DIR_NAME"
RECOVERY_OUT="$RK_INITRAMFS_DIR/$RK_INITRAMFS_RECOVERY_IMAGE"

pack_cpio() {
	local src="$1" out="$2"
	[ -d "$src" ] || fatal "Directory missing: $src"
	# 内核 init=/init 需要可执行位，否则 panic error -13 (EACCES)
	[ -f "$src/init" ] && chmod +x "$src/init"
	# Git 不跟踪空目录；强制带上挂载点，避免干净 clone 打出的 cpio 缺 /proc /sys
	mkdir -p "$src/proc" "$src/sys" "$src/dev"
	find "$src" -type f \( -path '*/bin/busybox' -o -path '*/sbin/*' -o -path '*/bin/*' \) -exec chmod +x {} + 2>/dev/null || true
	(
		cd "$src"
		find . -print0 | cpio --null -o --format=newc | gzip -9 > "$out"
	)
	notice "Generated: $out (from: $src)"
}

build_boot() {
	message "Packing Boot initramfs: $BOOT_SRC -> $BOOT_OUT"
	[ -d "$BOOT_SRC" ] || fatal "Common source missing: $BOOT_SRC"
	pack_cpio "$BOOT_SRC" "$BOOT_OUT"
}

stage_recovery() {
	[ -d "$BOOT_SRC" ] || fatal "Common source missing: $BOOT_SRC"
	[ -d "$RECOVERY_OVERLAY" ] || fatal "recovery overlay missing: $RECOVERY_OVERLAY"

	message "Assemble Recovery rootfs: $BOOT_SRC + $RECOVERY_OVERLAY -> $RECOVERY_STAGE"
	rm -rf "$RECOVERY_STAGE"
	mkdir -p "$RECOVERY_STAGE"
	# 公共源（不跟 .git / 备份）
	tar -C "$BOOT_SRC" --exclude='./.git' --exclude='./init.bak' -cf - . | tar -C "$RECOVERY_STAGE" -xf -
	# recovery 专有：init、resize2fs、预置 fb_menu 等
	tar -C "$RECOVERY_OVERLAY" -cf - . | tar -C "$RECOVERY_STAGE" -xf -
	chmod +x "$RECOVERY_STAGE/init" 2>/dev/null || true

	# 必须现编成功再打包，禁止 make 失败后 silently 沿用 overlay 里旧 fb_menu
	if [ -d "$RK_INITRAMFS_DIR/menu" ]; then
		message "Building recovery menu (fb_menu)..."
		make -C "$RK_INITRAMFS_DIR/menu" || \
			fatal "fb_menu build failed; refusing to pack stale recovery-overlay binary"
		mkdir -p "$RECOVERY_STAGE/usr/bin"
		cp -f "$RK_INITRAMFS_DIR/menu/fb_menu" "$RECOVERY_STAGE/usr/bin/fb_menu"
		chmod +x "$RECOVERY_STAGE/usr/bin/fb_menu"
	fi

	[ -x "$RECOVERY_STAGE/usr/bin/fb_menu" ] || fatal "Missing fb_menu; build menu/ or place binary in recovery-overlay/usr/bin/"
	[ -e "$RECOVERY_STAGE/sbin/resize2fs" ] || fatal "Missing resize2fs (expected in recovery-overlay/sbin/)"
}

build_recovery() {
	stage_recovery
	message "Packing Recovery initramfs: $RECOVERY_STAGE -> $RECOVERY_OUT"
	pack_cpio "$RECOVERY_STAGE" "$RECOVERY_OUT"
}

case "$TYPE" in
	initramfs|boot)
		build_boot
		;;
	recovery)
		build_recovery
		;;
	all)
		build_boot
		build_recovery
		;;
	*)
		cat <<EOF
Usage: $0 [boot|recovery|all]

  Common source: $BOOT_SRC
  recovery delta: $RECOVERY_OVERLAY (layered on common source)

  boot     - $BOOT_SRC -> $BOOT_OUT (boot.img / initramfs.cpio.gz)
  recovery - common source + overlay -> $RECOVERY_OUT (recovery.img / initramfs_recovery.cpio.gz)
  all      - pack both

Note: $RECOVERY_STAGE is a build artifact; do not maintain as source.
EOF
		exit 1
		;;
esac

finish_build mk-initramfs
