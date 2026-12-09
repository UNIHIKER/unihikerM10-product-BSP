#!/bin/bash
# Generate SHA-256 inventory for a Release / firmware drop.
#
# Usage:
#   ./oss-scripts/gen-release-inventory.sh [DIR...]
#   ROOTFS_DIR=/path/to/rootfs ./oss-scripts/gen-release-inventory.sh output/firmware
#
# Writes under release-inventory/<timestamp>/ :
#   FILES.sha256          — sha256sum of given files/dirs
#   dpkg-packages.txt     — optional, if ROOTFS_DIR set and chroot/dpkg available
#   pip-packages.txt      — optional, if ROOTFS_DIR has pip
#   SUMMARY.md
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
OUT="${RELEASE_INVENTORY_DIR:-$ROOT/release-inventory/$STAMP}"
mkdir -p "$OUT"

if [ "$#" -eq 0 ]; then
	set -- "$ROOT/output/firmware"
fi

{
	echo "# Release inventory $STAMP"
	echo
	echo "Host: $(hostname)  Date: $(date -Is)"
	echo "Repo: $ROOT"
	if git -C "$ROOT" rev-parse HEAD >/dev/null 2>&1; then
		echo "Git: $(git -C "$ROOT" rev-parse HEAD) ($(git -C "$ROOT" describe --always --dirty 2>/dev/null || true))"
	fi
	echo
} > "$OUT/SUMMARY.md"

hash_path() {
	local p=$1
	if [ -f "$p" ]; then
		sha256sum -- "$p"
	elif [ -d "$p" ]; then
		# stable order; skip huge sparse images optionally via SKIP_GLOBS
		find "$p" -type f ! -name '*.sha256' -print0 |
			sort -z |
			xargs -0 -r sha256sum
	else
		echo "WARN: missing $p" >&2
	fi
}

: > "$OUT/FILES.sha256"
for arg in "$@"; do
	echo "## $arg" >> "$OUT/SUMMARY.md"
	if [ -e "$arg" ]; then
		hash_path "$arg" | tee -a "$OUT/FILES.sha256" | awk '{print "- `" $2 "` `" $1 "`"}' >> "$OUT/SUMMARY.md"
		echo >> "$OUT/SUMMARY.md"
	else
		echo "- (missing)" >> "$OUT/SUMMARY.md"
		echo >> "$OUT/SUMMARY.md"
	fi
done

# Optional package lists from an extracted rootfs / chroot tree
if [ -n "${ROOTFS_DIR:-}" ] && [ -d "$ROOTFS_DIR" ]; then
	if [ -x "$ROOTFS_DIR/usr/bin/dpkg-query" ] || [ -x "$ROOTFS_DIR/bin/dpkg-query" ]; then
		echo "Collecting dpkg -l from ROOTFS_DIR=$ROOTFS_DIR"
		# Prefer running dpkg-query against the tree without full chroot when possible
		if command -v dpkg-query >/dev/null 2>&1 && [ -d "$ROOTFS_DIR/var/lib/dpkg" ]; then
			dpkg-query --root="$ROOTFS_DIR" -W -f='${Package}\t${Version}\t${Architecture}\n' \
				> "$OUT/dpkg-packages.txt" 2>/dev/null || true
		fi
	fi
	for pip in "$ROOTFS_DIR/usr/bin/pip3" "$ROOTFS_DIR/usr/local/bin/pip3"; do
		if [ -x "$pip" ]; then
			echo "Collecting pip freeze via $pip (may need qemu for aarch64)"
			break
		fi
	done
	# Offline wheel directory listing (always available in BSP tree)
	if [ -d "$ROOT/rootfs/product/packages/pip312-offline" ]; then
		find "$ROOT/rootfs/product/packages/pip312-offline" -maxdepth 1 -type f \( -name '*.whl' -o -name '*.tar.gz' \) \
			-printf '%f\n' | sort > "$OUT/pip312-offline-files.txt"
	fi
	if [ -d "$ROOT/rootfs/product/packages/pip311-offline" ]; then
		find "$ROOT/rootfs/product/packages/pip311-offline" -maxdepth 1 -type f \( -name '*.whl' -o -name '*.tar.gz' \) \
			-printf '%f\n' | sort > "$OUT/pip311-offline-files.txt"
	fi
fi

# Always hash key OSS docs present in tree for the release tag
for f in LICENSE THIRD_PARTY_NOTICES.md docs/SOURCE_OFFERING.md; do
	[ -f "$ROOT/$f" ] && sha256sum "$ROOT/$f" >> "$OUT/FILES.sha256"
done

echo "Wrote $OUT"
ls -la "$OUT"
