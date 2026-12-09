#!/bin/bash
# Lightweight secret / credential scan for the product BSP tree.
# Exit 1 if high-signal hits remain after allowlist filtering.
#
# Usage:
#   ./oss-scripts/secret-scan.sh
#   ./oss-scripts/secret-scan.sh --strict   # also fail on medium patterns
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ALLOW="$ROOT/oss-scripts/secret-scan-allowlist.txt"
STRICT=0
[ "${1:-}" = "--strict" ] && STRICT=1

cd "$ROOT"

# Paths never scanned (large / third-party / generated)
EXCLUDES=(
	--glob '!.git/**'
	--glob '!kernel/**'
	--glob '!u-boot/**'
	--glob '!rkbin/**'
	--glob '!prebuilts/**'
	--glob '!output/**'
	--glob '!release-inventory/**'
	--glob '!rootfs/debian/binary/**'
	--glob '!rootfs/product/packages/**'
	--glob '!*.whl'
	--glob '!*.ko'
	--glob '!*.so'
	--glob '!*.bin'
	--glob '!*.img'
	--glob '!*.ttf'
	--glob '!*.otf'
	--glob '!*.pdf'
	--glob '!*.7z'
	--glob '!*.zip'
	--glob '!*.tar'
	--glob '!*.tar.gz'
	--glob '!*.tar.bz2'
	--glob '!*.cpio.gz'
)

# High signal: private key headers, cloud tokens (not test fixtures)
HIGH_PATTERNS=(
	'BEGIN RSA PRIVATE KEY'
	'BEGIN OPENSSH PRIVATE KEY'
	'BEGIN EC PRIVATE KEY'
	'BEGIN PRIVATE KEY'
	'AKIA[0-9A-Z]{16}'
	'ghp_[A-Za-z0-9]{36}'
	'github_pat_[A-Za-z0-9_]{20,}'
	'xox[baprs]-[A-Za-z0-9-]{10,}'
)

MED_PATTERNS=(
	'-----BEGIN CERTIFICATE-----'
	'password\s*=\s*["'\'']?[A-Za-z0-9]{8,}'
	'api[_-]?key'
)

TMP=$(mktemp)
trap 'rm -f "$TMP"' EXIT

hit() {
	local pat=$1
	rg -n --hidden "${EXCLUDES[@]}" -e "$pat" . 2>/dev/null || true
}

filter_allow() {
	if [ ! -f "$ALLOW" ]; then
		cat
		return
	fi
	# Drop lines whose path matches any allowlist glob/substring
	while IFS= read -r line; do
		[ -z "$line" ] && continue
		skip=0
		while IFS= read -r rule || [ -n "$rule" ]; do
			[[ "$rule" =~ ^# ]] && continue
			[ -z "$rule" ] && continue
			case "$line" in
				*$rule*) skip=1; break ;;
			esac
		done < "$ALLOW"
		[ "$skip" -eq 0 ] && echo "$line"
	done
}

echo "== high-signal scan =="
: > "$TMP"
for pat in "${HIGH_PATTERNS[@]}"; do
	hit "$pat" | filter_allow >> "$TMP" || true
done

if [ -s "$TMP" ]; then
	echo "FAIL: high-signal secrets (after allowlist):"
	cat "$TMP"
	HIGH_FAIL=1
else
	echo "OK: no high-signal hits"
	HIGH_FAIL=0
fi

if [ "$STRICT" -eq 1 ]; then
	echo "== medium-signal scan (--strict) =="
	: > "$TMP"
	for pat in "${MED_PATTERNS[@]}"; do
		hit "$pat" | filter_allow >> "$TMP" || true
	done
	if [ -s "$TMP" ]; then
		echo "FAIL: medium-signal hits:"
		cat "$TMP"
		exit 1
	fi
	echo "OK: no medium-signal hits"
fi

exit "$HIGH_FAIL"
