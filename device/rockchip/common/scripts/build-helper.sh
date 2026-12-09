#!/bin/bash

rk_log() {
	local color="$1"
	shift
	echo -e "\e[${color}m$*\e[0m"
}

message() { rk_log 36 "$@"; }
notice()  { rk_log 35 "$@"; }
warning() { rk_log 33 "$@"; }
error()   { rk_log 91 "$@"; }
fatal()   { rk_log 31 "$@"; exit 1; }

usage_oneline() {
	printf "  %-28s %s\n" "$1" "${*:2}"
}

run_cmd() {
	message ">>> $*"
	"$@"
}

# device 下配置路径，如 kernel/config -> $RK_CHIP_DIR/kernel/config
chip_config_path() {
	echo "$RK_CHIP_DIR/$1"
}

kernel_make_jobs() {
	local j="${RK_KERNEL_JOBS:-$(nproc)}"
	[ -n "$j" ] || j=$(nproc)
	echo "$j"
}

require_cmd() {
	for c in "$@"; do
		command -v "$c" >/dev/null 2>&1 || fatal "Missing command: $c"
	done
}

finish_build() {
	notice "Done: ${FUNCNAME[1]:-$1}"
}
