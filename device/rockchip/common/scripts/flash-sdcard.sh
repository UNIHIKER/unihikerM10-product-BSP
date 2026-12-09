#!/bin/bash
# 将 output/firmware 散镜写入 TF/SD（PC 读卡器或板内 TF 槽）
# 不依赖 RKDevTool「切换存储到 SD」或 rk_ddrbin_tool。
#
# 用法:
#   sudo ./scripts/flash-sdcard.sh /dev/sdX          # PC USB 读卡器
#   sudo ./scripts/flash-sdcard.sh /dev/mmcblk0      # 板子从 eMMC 启动后，TF 槽
#   ./build.sh flash-sdcard /dev/sdX
#
# 前置: ./build.sh firmware 或 all（散镜齐全）

set -e
source "$(dirname "$0")/build-env.sh"
source "$(dirname "$0")/build-helper.sh"

DRY_RUN=0
YES=0
IDB_ONLY=0
IDB_MERGED=0
IDB_LOADER=""
DEV=""

usage() {
	cat <<EOF
Usage: $(basename "$0") [options] <block-device>

Options:
  -n, --dry-run    Print commands only
  -y, --yes        Skip interactive confirmation (dangerous)
  --idb-only       Update LBA64 idbloader only (no repartition, no uboot/rootfs rewrite)
  --idb-merged     LBA64 only: write full sd_emmc Loader (BOOT format, experimental)
  --loader <bin>   With --idb-only: path to full LBA64 Loader (BOOT format)

Examples:
  sudo $0 /dev/sdb
  sudo $0 -y --idb-only /dev/sdb
  sudo $0 -y --idb-only --loader $RK_FIRMWARE_DIR/rk3308_loader_uart0_m0_emmc_port_support_sd_20190717.bin /dev/sdb
  sudo $0 -y --idb-merged /dev/sdb
  sudo $0 -y /dev/mmcblk0

Notes:
  - Create GPT per device/.../parameter-8G.txt and write each .img
  - idbloader.img at LBA 64 (Rockchip rksd IDB, not raw MiniLoaderAll)
  - Matches boot.cmd: p4=recovery p5=swap p6=boot p7=rootfs p8=overlay
EOF
}


while [ $# -gt 0 ]; do
	case "$1" in
		-n|--dry-run) DRY_RUN=1; shift ;;
		-y|--yes) YES=1; shift ;;
		--idb-only) IDB_ONLY=1; shift ;;
		--idb-merged) IDB_MERGED=1; IDB_ONLY=1; shift ;;
		--loader)
			shift
			[ -n "${1:-}" ] || fatal "--loader requires a .bin path"
			IDB_LOADER="$1"
			IDB_ONLY=1
			shift
			;;
		-h|--help) usage; exit 0 ;;
		-*) fatal "Unknown option: $1" ;;
		*)
			[ -z "$DEV" ] || fatal "Unexpected argument: $1"
			DEV="$1"
			shift
			;;
	esac
done

[ -n "$DEV" ] || { usage; exit 1; }
[ -b "$DEV" ] || fatal "Not a block device: $DEV"

if [[ "$DEV" =~ mmcblk|nvme|loop ]]; then
	PART_PREFIX="${DEV}p"
else
	PART_PREFIX="${DEV}"
fi

part_dev() { echo "${PART_PREFIX}$1"; }

PARAM="$RK_FIRMWARE_DIR/parameter.txt"
[ -f "$PARAM" ] || fatal "Missing $PARAM; run ./build.sh firmware first"

# 与 parameter-8G.txt CMDLINE 一致（扇区 512B）
declare -A PART_SIZE=(
	[uboot]=0x1000
	[trust]=0x1000
	[misc]=0x800
	[recovery]=0x19000
	[swap]=0x100000
	[boot]=0x38000
	[rootfs]=0x1000000
)
declare -A PART_OFF=(
	[uboot]=0x2000
	[trust]=0x3000
	[misc]=0x4000
	[recovery]=0x4800
	[swap]=0x1D800
	[boot]=0x11D800
	[rootfs]=0x155800
	[overlayfs]=0x1155800
)

declare -A PART_IMG=(
	[uboot]=uboot.img
	[trust]=trust.img
	[misc]=misc.img
	[recovery]=recovery.img
	[boot]=boot.img
	[rootfs]=rootfs.img
)

run_or_echo() {
	if [ "$DRY_RUN" = 1 ]; then
		echo "[dry-run] $*"
	else
		run_cmd "$@"
	fi
}

disk_sectors() {
	blockdev --getsz "$DEV"
}

min_sectors() {
	echo $(( PART_OFF[overlayfs] + 64 * 1024 * 1024 / 512 ))
}

do_dd() {
	local img="$1" dest="$2"
	[ -f "$img" ] || fatal "Missing image: $img"
	local img_sz sec_sz
	img_sz=$(stat -c%s "$img")
	sec_sz=$(blockdev --getss "$DEV" 2>/dev/null || echo 512)
	if [ "$sec_sz" != 512 ]; then
		warning "Device sector size ${sec_sz}; still writing 512B LBA (most readers use 512)"
	fi
	if [ "$DRY_RUN" = 1 ]; then
		echo "[dry-run] dd if=$img of=$dest bs=4M conv=fsync"
		return
	fi
	message "Writing $(basename "$img") -> $dest"
	dd if="$img" of="$dest" bs=4M conv=fsync status=progress
}

if [ "$IDB_ONLY" = 1 ]; then
	if [ -n "$IDB_LOADER" ]; then
		:
	elif [ "$IDB_MERGED" = 1 ]; then
		message "========== TF LBA64 only (full sd_emmc Loader) =========="
	else
		message "========== Update TF idbloader (LBA64) only =========="
	fi
else
	message "========== Build TF/SD boot card =========="
fi
notice "Target device: $DEV"
notice "Firmware dir: $RK_FIRMWARE_DIR"

IDB_IMAGE=""
if [ -n "$IDB_LOADER" ]; then
	[[ "$IDB_LOADER" = /* ]] || IDB_LOADER="$RK_SDK_DIR/$IDB_LOADER"
	[ -f "$IDB_LOADER" ] || fatal "Loader not found: $IDB_LOADER"
	IDB_IMAGE="$IDB_LOADER"
	message "========== TF LBA64 only (custom Loader) =========="
elif [ "$IDB_MERGED" = 1 ]; then
	IDB_IMAGE=$(ls -1 "$RK_FIRMWARE_DIR"/rk3308_loader_uart0_m0_sd_emmc_*.bin 2>/dev/null | head -1)
	if [ -z "$IDB_IMAGE" ]; then
		notice "sd_emmc Loader not found; trying build..."
		(cd "$RK_UBOOT_DIR" && ./make.sh loader "$RK_CHIP_DIR/RK3308MINIALL_UART0_SD_EMMC.ini") || true
		IDB_IMAGE=$(ls -1 "$RK_UBOOT_DIR"/rk3308_loader_uart0_m0_sd_emmc_*.bin 2>/dev/null | head -1)
		[ -n "$IDB_IMAGE" ] && cp -f "$IDB_IMAGE" "$RK_FIRMWARE_DIR/"
		IDB_IMAGE=$(ls -1 "$RK_FIRMWARE_DIR"/rk3308_loader_uart0_m0_sd_emmc_*.bin 2>/dev/null | head -1)
	fi
	[ -n "$IDB_IMAGE" ] || fatal "Missing rk3308_loader_uart0_m0_sd_emmc_*.bin"
else
	if [ ! -f "$RK_FIRMWARE_DIR/idbloader.img" ]; then
		notice "idbloader.img not found; generating..."
		"$RK_SCRIPTS_DIR/mk-idbloader.sh"
	fi
	IDB_IMAGE="$RK_FIRMWARE_DIR/idbloader.img"
	[ -f "$IDB_IMAGE" ] || fatal "Missing idbloader.img"
fi

if [ "$IDB_ONLY" = 1 ]; then
	if [ "$YES" != 1 ] && [ "$DRY_RUN" != 1 ]; then
		warning "Will overwrite Loader on $DEV from LBA64 ($(basename "$IDB_IMAGE"), ~$(stat -c%s "$IDB_IMAGE") bytes)"
		lsblk "$DEV" 2>/dev/null || true
		read -r -p "Continue? Type yes: " ans
		[ "$ans" = "yes" ] || fatal "Aborted"
	fi
	require_cmd dd
	if [ "$DRY_RUN" = 1 ]; then
		echo "[dry-run] dd if=$IDB_IMAGE of=$DEV bs=512 seek=64 conv=notrunc"
	else
		message "Writing $(basename "$IDB_IMAGE") @ LBA 64"
		dd if="$IDB_IMAGE" of="$DEV" bs=512 seek=64 conv=notrunc status=none
		sync
	fi
	finish_build flash-sdcard
	notice "Done. LBA64 only; partition images unchanged"
	[ "$IDB_MERGED" = 1 ] && notice "If UART shows only DDR Version V1.26, sd_emmc DDR mismatches this chip; use --idb-only"
	[ -n "$IDB_LOADER" ] && notice "Custom Loader is BOOT format; UART should be uart0; watch for SdmmcInit / Load uboot"
	exit 0
fi

notice "Parameter file: $PARAM"
sectors=$(disk_sectors)
need=$(min_sectors)
if [ "$sectors" -lt "$need" ]; then
	fatal "Card too small: ${sectors} sectors < ~$(( need * 512 / 1024 / 1024 ))MiB required"
fi
notice "Card size: $(( sectors * 512 / 1024 / 1024 )) MiB"

for k in uboot trust misc recovery boot rootfs; do
	f="$RK_FIRMWARE_DIR/${PART_IMG[$k]}"
	[ -f "$f" ] || fatal "Missing $f; run ./build.sh all or complete firmware"
done

if [ "$YES" != 1 ] && [ "$DRY_RUN" != 1 ]; then
	warning "Will wipe all partitions on $DEV and reflash!"
	lsblk "$DEV" 2>/dev/null || true
	read -r -p "Continue? Type yes: " ans
	[ "$ans" = "yes" ] || fatal "Aborted"
fi

require_cmd sgdisk blockdev dd

if [ "$DRY_RUN" != 1 ]; then
	for p in $(lsblk -ln -o NAME "$DEV" 2>/dev/null | tail -n +2); do
		umount -f "/dev/$p" 2>/dev/null || true
	done
fi

# GPT 分区名与 Rockchip / boot.cmd 编号一致
sgdisk_cmds() {
	# sgdisk 仅接受十进制扇区；勿用 +0x1000 字面量
	echo "-og"
	echo "-n 1:$((PART_OFF[uboot])):+$((PART_SIZE[uboot]))"
	echo "-c 1:uboot"
	echo "-n 2:$((PART_OFF[trust])):+$((PART_SIZE[trust]))"
	echo "-c 2:trust"
	echo "-n 3:$((PART_OFF[misc])):+$((PART_SIZE[misc]))"
	echo "-c 3:misc"
	echo "-n 4:$((PART_OFF[recovery])):+$((PART_SIZE[recovery]))"
	echo "-c 4:recovery"
	echo "-n 5:$((PART_OFF[swap])):+$((PART_SIZE[swap]))"
	echo "-c 5:swap"
	echo "-n 6:$((PART_OFF[boot])):+$((PART_SIZE[boot]))"
	echo "-c 6:boot"
	echo "-n 7:$((PART_OFF[rootfs])):+$((PART_SIZE[rootfs]))"
	echo "-c 7:rootfs"
	echo "-n 8:$((PART_OFF[overlayfs])):0"
	echo "-c 8:overlay"
}

if [ "$DRY_RUN" = 1 ]; then
	echo "[dry-run] sgdisk $(sgdisk_cmds | tr '\n' ' ') $DEV"
else
	message "Creating GPT..."
	mapfile -t SG_ARGS < <(sgdisk_cmds)
	run_cmd sgdisk "${SG_ARGS[@]}" "$DEV"
	run_cmd sgdisk -v "$DEV"
fi

# IDB（ddr+miniloader，BootROM/Loader 从 LBA64 加载）
if [ "$DRY_RUN" = 1 ]; then
	echo "[dry-run] dd if=idbloader.img of=$DEV bs=512 seek=64 conv=notrunc"
else
	message "Writing idbloader.img @ LBA 64"
	dd if="$RK_FIRMWARE_DIR/idbloader.img" of="$DEV" bs=512 seek=64 conv=notrunc status=none
fi

do_dd "$RK_FIRMWARE_DIR/uboot.img"    "$(part_dev 1)"
do_dd "$RK_FIRMWARE_DIR/trust.img"    "$(part_dev 2)"
do_dd "$RK_FIRMWARE_DIR/misc.img"     "$(part_dev 3)"
do_dd "$RK_FIRMWARE_DIR/recovery.img" "$(part_dev 4)"
# p5=swap：不写镜像，首次开机由 zram-setup 做 mkswap
do_dd "$RK_FIRMWARE_DIR/boot.img"     "$(part_dev 6)"
do_dd "$RK_FIRMWARE_DIR/rootfs.img"   "$(part_dev 7)"

notice "swap (p5) / overlay (p8) left empty; zram-setup mkswap; overlay mounted on first boot"
if [ "$DRY_RUN" != 1 ]; then
	sync
	partprobe "$DEV" 2>/dev/null || true
fi

finish_build flash-sdcard
notice "Done. Blank eMMC can cold-boot from this TF alone (proper idbloader at LBA64)"
notice "U-Boot boot order: TF with IDB/boot.scr first; if TF inserted but eMMC boots, rebuild loader and reflash uboot"
