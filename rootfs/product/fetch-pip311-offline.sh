#!/bin/bash
# 在宿主机（需能访问 PyPI）预拉 aarch64/cp311 轮子到 packages/pip311-offline/
# 用法:
#   unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY
#   ./rootfs/product/fetch-pip311-offline.sh
#
# 也可在板子/qemu chroot 内直接:
#   python3.11 -m pip download -d /media/packages/pip311-offline -r /media/packages/pip311-offline/requirements.txt

set -e
ROOT="$(cd "$(dirname "$0")" && pwd)"
OUT="$ROOT/packages/pip311-offline"
REQ="$OUT/requirements.txt"
# shellcheck source=/dev/null
source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/mirror-env.sh"
INDEX="${RK_PIP_INDEX_URL:-${PIP_INDEX_URL:-https://pypi.org/simple}}"
[ -n "${RK_PIP_TRUSTED_HOST:-}" ] && PIP_TRUSTED_HOST="${RK_PIP_TRUSTED_HOST}"

mkdir -p "$OUT"
[ -f "$REQ" ] || { echo "Missing $REQ"; exit 1; }

# 清掉失效代理，避免 ProxyError
unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY all_proxy ALL_PROXY
export http_proxy= https_proxy= HTTP_PROXY= HTTPS_PROXY=

echo "Download dir: $OUT"
echo "Index URL: $INDEX"

TRUSTED_ARGS=(--trusted-host files.pythonhosted.org)
[ -n "${PIP_TRUSTED_HOST:-}" ] && TRUSTED_ARGS+=(--trusted-host "$PIP_TRUSTED_HOST")

# 逐包下载：单个失败不回滚已下好的轮子
while IFS= read -r pkg || [ -n "$pkg" ]; do
	pkg="${pkg%%#*}"
	pkg="$(echo "$pkg" | tr -d '[:space:]')"
	[ -n "$pkg" ] || continue

	echo "==== $pkg ===="
	if python3 -m pip download \
		-d "$OUT" \
		-i "$INDEX" \
		"${TRUSTED_ARGS[@]}" \
		--platform manylinux2014_aarch64 \
		--platform manylinux_2_17_aarch64 \
		--platform manylinux_2_27_aarch64 \
		--platform manylinux_2_28_aarch64 \
		--platform linux_aarch64 \
		--python-version 311 \
		--implementation cp \
		--abi cp311 \
		--only-binary=:all: \
		"$pkg"; then
		continue
	fi
	echo "No aarch64 wheel; fetching sdist (avoid host-arch wheel): $pkg"
	python3 -m pip download \
		--no-binary=:all: \
		-d "$OUT" \
		-i "$INDEX" \
		"${TRUSTED_ARGS[@]}" \
		"$pkg" \
		|| echo "Warning: skipping $pkg"
done < "$REQ"

echo "Done. Offline package count: $(find "$OUT" -type f \( -name '*.whl' -o -name '*.tar.gz' -o -name '*.zip' \) | wc -l)"
du -sh "$OUT"
