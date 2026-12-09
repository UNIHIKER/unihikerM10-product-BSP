#!/bin/bash -e
# 挂在 Rockchip ./build.sh 上，不复制它的命令解析。
# rootfs / rootfs-upgrade：基础包已在则直接做产品阶段，没有则先 live-build。

usage_hook()
{
	usage_oneline "recovery" "build FAT recovery.img from the shared kernel tree"
	usage_oneline "rootfs-upgrade" "from base tarball, redo product rootfs and pack"
}

BUILD_CMDS="recovery rootfs rootfs-upgrade"
build_hook()
{
	case "$1" in
		recovery)
			message "编译产品 recovery（独立内核配置，打 FAT recovery.img）"
			"$RK_SCRIPTS_DIR/mk-recovery.sh"
			;;
		rootfs)
			[ "${RK_ROOTFS_SYSTEM:-debian}" = debian ] || return 0
			[ -d "$RK_SDK_DIR/rootfs/product" ] || return 0
			message "基础 rootfs 已完成，继续做产品定制"
			"$RK_SCRIPTS_DIR/mk-rootfs-product.sh" upgrade
			;;
		rootfs-upgrade)
			message "在 debian/binary 上重做产品定制并打包"
			"$RK_SCRIPTS_DIR/mk-rootfs-product.sh" upgrade
			;;
	esac
}

source "${RK_BUILD_HELPER:-$(dirname "$(realpath "$0")")/build-helper}"
