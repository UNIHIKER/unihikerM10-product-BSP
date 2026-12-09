#!/usr/bin/env bash
# Pack offline build resources into .release-staging/ for a packages Release.
#
# Directory pools (apt / pip311 / pip312) → independent ~300MB *.7z volumes.
# Single tarballs (pyenv / python / SIoT) → copied as-is.
#
# Usage (repo root or any cwd):
#   ./scripts/packages/pack.sh
#
# Env:
#   RK_PACKAGES_VOLUME_BYTES  max bytes per 7z (default 300MiB)

set -euo pipefail
# shellcheck source=/dev/null
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

require_cmd 7z python3

echo "Staging → $STAGING_DIR"
rm -rf "$STAGING_DIR"
mkdir -p "$STAGING_DIR"

EXCLUDES="packages.list,requirements.txt,README.md,README"

for kind in "${DIR_KINDS[@]}"; do
	src_rel="$(dir_kind_src "$kind")"
	src="$PACKAGES_DIR/$src_rel"
	if [ ! -d "$src" ]; then
		echo "Warning: skip missing $src"
		continue
	fi
	echo "Packing kind=$kind from $src_rel ..."
	python3 "$PACKAGES_SCRIPT_DIR/_binpack_7z.py" \
		"$src" "$STAGING_DIR" "$kind" "$VOLUME_BYTES" "$EXCLUDES"
done

for entry in "${SINGLE_FILES[@]}"; do
	name="${entry%%:*}"
	kind="${entry##*:}"
	src="$PACKAGES_DIR/$name"
	if [ ! -f "$src" ]; then
		echo "Warning: skip missing single file $name ($kind)"
		continue
	fi
	echo "Copy $name (kind=$kind)"
	cp -f "$src" "$STAGING_DIR/$name"
done

echo "Done. Staging contents:"
du -h "$STAGING_DIR"/* 2>/dev/null | sort -h || echo "(empty)"
echo
echo "Next: ./scripts/packages/gen-manifest.sh <version>"
echo "  e.g. ./scripts/packages/gen-manifest.sh 0.5.0"
