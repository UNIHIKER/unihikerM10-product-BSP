#!/bin/bash
# 生成 FAT 格式的 boot.img / recovery.img（Unihiker 分区格式）

set -e
source "$(dirname "$0")/build-env.sh"
source "$(dirname "$0")/build-helper.sh"

usage() {
	echo "Usage: $0 <boot|recovery> <staging_dir> <output.img> [size_mb]"
	exit 1
}

[ $# -ge 3 ] || usage

PART_TYPE="$1"
STAGING="$2"
OUTPUT="$3"
SIZE_MB="${4:-}"

case "$PART_TYPE" in
	boot)     SIZE_MB="${SIZE_MB:-$RK_BOOT_IMG_SIZE_MB}" ;;
	recovery) SIZE_MB="${SIZE_MB:-$RK_RECOVERY_IMG_SIZE_MB}" ;;
	*) usage ;;
esac

require_cmd mkfs.vfat mcopy mmd

[ -d "$STAGING" ] || fatal "staging directory missing: $STAGING"

# 避免 mtools 交互式等待（目录已存在等）
export MTOOLS_SKIP_CHECK=1

TMP_IMG="$(mktemp --suffix=.img)"
trap 'rm -f "$TMP_IMG"' EXIT

CONTENT_MB=$(( $(du -sm "$STAGING" | cut -f1) + 4 ))
[ "$CONTENT_MB" -gt "$SIZE_MB" ] && SIZE_MB="$CONTENT_MB"

FILE_COUNT="$(find "$STAGING" -type f | wc -l)"
message "Creating FAT image ${PART_TYPE} (${SIZE_MB}MB, ${FILE_COUNT} files)..."

if dd if=/dev/zero of="$TMP_IMG" bs=1M count="$SIZE_MB" status=progress 2>/dev/null; then
	:
else
	dd if=/dev/zero of="$TMP_IMG" bs=1M count="$SIZE_MB" status=none
fi
mkfs.vfat -F 16 -n "${PART_TYPE^^}" "$TMP_IMG" 2>/dev/null || \
	mkfs.vfat -F 16 -n BOOT "$TMP_IMG" >/dev/null

# 在内核树外执行，避免函数在管道子 shell 中不可见
_fat_ensure_dir() {
	local dir="$1"
	local acc="" part
	[ "$dir" = "." ] || [ -z "$dir" ] && return 0
	IFS='/' read -ra parts <<< "$dir"
	for part in "${parts[@]}"; do
		[ -z "$part" ] && continue
		acc="${acc:+$acc/}$part"
		# -D s：已存在则跳过，防止 mmd 阻塞等待输入
		mmd -D s -i "$TMP_IMG" "::$acc" 2>/dev/null || true
	done
}

message "Writing FAT files..."
declare -A FAT_DIRS_DONE=()
(
	cd "$STAGING"
	while IFS= read -r f; do
		f="${f#./}"
		[ -n "$f" ] || continue
		dir="$(dirname "$f")"
		if [ "$dir" != "." ] && [ -n "$dir" ] && [ -z "${FAT_DIRS_DONE[$dir]+x}" ]; then
			_fat_ensure_dir "$dir"
			FAT_DIRS_DONE[$dir]=1
		fi
		if [ "$dir" = "." ]; then
			mcopy -o -i "$TMP_IMG" "$f" "::/"
		else
			mcopy -o -i "$TMP_IMG" "$f" "::/$dir/"
		fi
	done < <(find . -type f | sort)
)

message "Saving to $(basename "$OUTPUT")..."
mkdir -p "$(dirname "$OUTPUT")"
cp -f "$TMP_IMG" "$OUTPUT"
notice "Generated $PART_TYPE image: $OUTPUT (${SIZE_MB}MB)"
