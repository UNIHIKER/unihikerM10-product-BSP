#!/bin/bash
# 兼容入口：转发到隔离后的 old-img/mk-update.sh（不再编译 U-Boot / 不改新固件）
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NEW="$ROOT/old-img/mk-update.sh"
[ -x "$NEW" ] || { echo "Not found: $NEW" >&2; exit 1; }

args=()
if [ "${OLD_PACK_ROOTFS:-1}" = "0" ]; then
	args+=(--no-rootfs)
fi
if [ "${OLD_SKIP_BOOTSCR:-0}" = "1" ]; then
	args+=(--no-bootscr)
fi
exec "$NEW" "${args[@]}" "$@"
