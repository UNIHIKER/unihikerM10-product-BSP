#!/bin/bash
# Generate a BusyBox 1.37.0 .config that enables applets listed in
# busybox-1.37.0.applets.txt (from the shipped AArch64 binary --list).
#
# Usage (on a host with BusyBox 1.37.0 sources extracted):
#   ./gen-busybox-config.sh /path/to/busybox-1.37.0
# Writes: busybox-1.37.0.config next to this script.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
APPLET_LIST="$ROOT/busybox-1.37.0.applets.txt"
OUT="$ROOT/busybox-1.37.0.config"
SRC="${1:-}"

if [ -z "$SRC" ] || [ ! -d "$SRC" ]; then
	echo "usage: $0 /path/to/busybox-1.37.0" >&2
	exit 1
fi
if [ ! -f "$APPLET_LIST" ]; then
	echo "missing $APPLET_LIST" >&2
	exit 1
fi

make -C "$SRC" defconfig
# Disable all applets first where possible, then enable listed ones.
# BusyBox uses CONFIG_<APPLET> / CONFIG_FEATURE_*; map common names.
while read -r applet; do
	[ -z "$applet" ] && continue
	upper=$(echo "$applet" | tr 'a-z' 'A-Z' | tr '-' '_')
	# try common config symbols
	for sym in "CONFIG_$upper" "CONFIG_${upper//\+/_}"; do
		if grep -q "^# ${sym} is not set" "$SRC/.config" 2>/dev/null || \
		   grep -q "^${sym}=" "$SRC/.config" 2>/dev/null; then
			sed -i "s/^# ${sym} is not set/${sym}=y/; s/^${sym}=.*/${sym}=y/" "$SRC/.config" || true
		fi
	done
done < "$APPLET_LIST"

# Static aarch64-friendly defaults
sed -i 's/^# CONFIG_STATIC is not set/CONFIG_STATIC=y/; s/^CONFIG_STATIC=.*/CONFIG_STATIC=y/' "$SRC/.config" || true

cp "$SRC/.config" "$OUT"
echo "wrote $OUT"
echo "Note: manually verify against: qemu-aarch64-static busybox --list"
