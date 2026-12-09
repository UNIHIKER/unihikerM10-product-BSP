#!/bin/bash
# 在宿主机（需能访问 PyPI）预拉 aarch64/cp312 轮子到 packages/pip312-offline/
# 逐包下载：某一个没有 aarch64 轮子时，不影响已经下好的包。
# 用法:
#   unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY
#   ./rootfs/product/fetch-pip312-offline.sh

set -e
ROOT="$(cd "$(dirname "$0")" && pwd)"
OUT="$ROOT/packages/pip312-offline"
REQ="$OUT/requirements.txt"
# shellcheck source=/dev/null
source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/mirror-env.sh"
INDEX="${RK_PIP_INDEX_URL:-${PIP_INDEX_URL:-https://pypi.org/simple}}"
[ -n "${RK_PIP_TRUSTED_HOST:-}" ] && PIP_TRUSTED_HOST="${RK_PIP_TRUSTED_HOST}"

# dbus-python / pycairo / PyGObject 在 --no-index 下编译时，隔离构建要能从本目录找到这些包。
# 不写进 requirements.txt，避免 upgrade.sh 把它们当成用户库装进 python3.12。
BUILD_PKGS="meson meson-python ninja patchelf pyproject-metadata setuptools wheel"

mkdir -p "$OUT"
[ -f "$REQ" ] || { echo "Missing $REQ"; exit 1; }

unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY all_proxy ALL_PROXY
export http_proxy= https_proxy= HTTP_PROXY= HTTPS_PROXY=

echo "Download dir: $OUT"
echo "Index URL: $INDEX"

TRUSTED_ARGS=(--trusted-host files.pythonhosted.org)
[ -n "${PIP_TRUSTED_HOST:-}" ] && TRUSTED_ARGS+=(--trusted-host "$PIP_TRUSTED_HOST")

download_one() {
	local pkg="$1"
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
		--python-version 312 \
		--implementation cp \
		--abi cp312 \
		--only-binary=:all: \
		"$pkg"; then
		return 0
	fi
	# 纯 Python 常有 py3-none-any.whl；先试 any，避免只剩 sdist
	if python3 -m pip download \
		-d "$OUT" \
		-i "$INDEX" \
		"${TRUSTED_ARGS[@]}" \
		--python-version 312 \
		--implementation cp \
		--abi none \
		--platform any \
		--only-binary=:all: \
		--no-deps \
		"$pkg"; then
		return 0
	fi
	# sdist 必须 --no-deps，否则 pip 会拉下宿主机 arch 的依赖轮子。
	# 传递依赖请写进 requirements.txt（例如 pyautogui → pymsgbox）。
	echo "No aarch64/any wheel; fetching sdist (avoid host-arch wheel): $pkg"
	python3 -m pip download \
		--no-binary=:all: \
		--no-deps \
		-d "$OUT" \
		-i "$INDEX" \
		"${TRUSTED_ARGS[@]}" \
		"$pkg" \
		|| echo "Warning: skipping $pkg"
}

while IFS= read -r pkg || [ -n "$pkg" ]; do
	pkg="${pkg%%#*}"
	pkg="$(echo "$pkg" | tr -d '[:space:]')"
	[ -n "$pkg" ] || continue
	download_one "$pkg"
done < "$REQ"

echo "==== Build deps (dbus-python / pycairo / PyGObject) ===="
for pkg in $BUILD_PKGS; do
	download_one "$pkg"
done

echo "Done. Offline package count: $(find "$OUT" -type f \( -name '*.whl' -o -name '*.tar.gz' -o -name '*.zip' \) | wc -l)"
du -sh "$OUT"
