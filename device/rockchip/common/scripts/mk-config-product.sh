#!/bin/bash
# 板级 defconfig 切换（对齐 RK3576 lunch / *_defconfig）

set -e
source "$(dirname "$0")/build-env.sh"
source "$(dirname "$0")/build-helper.sh"

switch_defconfig() {
	local name="$1"
	local file="$RK_CHIPS_DIR/${name%.defconfig}/${name}"
	[ -f "$file" ] || file="$RK_CHIPS_DIR/rk3308bs-unihiker/$name"
	[ -f "$file" ] || fatal "defconfig not found: $name"

	local chip_dir="$(dirname "$file")"
	local chip_name="$(basename "$chip_dir")"

	notice "Switched to: $chip_name / $name"

	rm -f "$RK_CHIP_DIR"
	ln -sfn "$chip_dir" "$RK_CHIP_DIR"

	rm -f "$RK_DEFCONFIG_LINK"
	ln -sfn "$file" "$RK_DEFCONFIG_LINK"

	# 导出板级变量
	rm -f "$RK_BOARD_ENV"
	grep -E '^[A-Za-z_][A-Za-z0-9_]*=' "$file" | grep -v '^#' > "$RK_BOARD_ENV"

	notice "Board config written: $RK_BOARD_ENV"
	cat "$RK_BOARD_ENV"
}

list_defconfigs() {
	find "$RK_CHIPS_DIR" -name '*_defconfig' | while read -r f; do
		echo "  $(basename "$(dirname "$f")")/$(basename "$f")"
	done
}

CMD="${1:-}"

case "$CMD" in
	""|lunch|defconfig)
		switch_defconfig "${2:-unihiker_defconfig}"
		;;
	boardinfo)
		[ -f "$RK_BOARD_ENV" ] && cat "$RK_BOARD_ENV" || \
			warning "No board selected; run: ./build.sh lunch"
		;;
	list)
		message "Available defconfigs:"
		list_defconfigs
		;;
	*_defconfig)
		switch_defconfig "$CMD"
		;;
	*)
		echo "Usage: $0 [lunch|defconfig|boardinfo|list|<name>_defconfig]"
		exit 1
		;;
esac
