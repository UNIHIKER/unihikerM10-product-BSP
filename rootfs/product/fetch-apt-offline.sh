#!/bin/bash
# 在宿主机（amd64 即可）预拉 bookworm/arm64 .deb 到 packages/apt-offline/
# 不执行 arm64 二进制，避开 qemu-user 崩 apt 的问题。
#
# 用法:
#   unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY
#   ./rootfs/product/fetch-apt-offline.sh
# 可选镜像:
#   RK_MIRROR=aliyun ./rootfs/product/fetch-apt-offline.sh

set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
OUT="$ROOT/packages/apt-offline"
LIST="$OUT/packages.list"
# shellcheck source=/dev/null
source "$ROOT/../../scripts/mirror-env.sh"
MIRROR="${RK_MIRROR:-official}"
DEB="${RK_APT_MIRROR_URL}"
SEC="${RK_APT_SECURITY_URL}"

[ -f "$LIST" ] || { echo "Missing $LIST"; exit 1; }

unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY all_proxy ALL_PROXY || true
export http_proxy= https_proxy= HTTP_PROXY= HTTPS_PROXY=

WORKDIR="$(mktemp -d /tmp/apt-offline-XXXXXX)"
cleanup() { rm -rf "$WORKDIR"; }
trap cleanup EXIT

mkdir -p \
	"$WORKDIR/etc/apt/apt.conf.d" \
	"$WORKDIR/var/lib/apt/lists/partial" \
	"$WORKDIR/var/cache/apt/archives/partial" \
	"$WORKDIR/var/lib/dpkg" \
	"$OUT"

touch "$WORKDIR/var/lib/dpkg/status"
cat > "$WORKDIR/etc/apt/sources.list" <<EOF
deb [arch=arm64] ${DEB} bookworm main contrib non-free non-free-firmware
deb [arch=arm64] ${DEB} bookworm-updates main contrib non-free non-free-firmware
deb [arch=arm64] ${SEC} bookworm-security main contrib non-free non-free-firmware
EOF

# 宿主机未必有 Debian bookworm keyring；离线拉取只下包不安装，允许未认证索引
APT=(apt-get
	-o "Dir=$WORKDIR"
	-o "Dir::State=$WORKDIR/var/lib/apt"
	-o "Dir::Cache=$WORKDIR/var/cache/apt"
	-o "Dir::Etc=$WORKDIR/etc/apt"
	-o "Dir::State::status=$WORKDIR/var/lib/dpkg/status"
	-o "APT::Architecture=arm64"
	-o "APT::Architectures=arm64"
	-o "APT::Install-Recommends=false"
	-o "Acquire::AllowInsecureRepositories=true"
	-o "Acquire::AllowDowngradeToInsecureRepositories=true"
	-o "APT::Get::AllowUnauthenticated=true"
	-o "Acquire::Check-Valid-Until=false"
)

# 若系统已装 debian-archive-keyring，挂上更好
if [ -f /usr/share/keyrings/debian-archive-keyring.gpg ]; then
	sed -i 's#deb \[arch=arm64\]#deb [arch=arm64 signed-by=/usr/share/keyrings/debian-archive-keyring.gpg]#' \
		"$WORKDIR/etc/apt/sources.list"
fi

PKGS=()
while IFS= read -r line || [ -n "$line" ]; do
	line="${line%%#*}"
	line="$(echo "$line" | tr -d '[:space:]')"
	[ -n "$line" ] || continue
	PKGS+=("$line")
done < "$LIST"

echo "Mirror: $MIRROR ($DEB)"
echo "Output: $OUT"
echo "Packages (${#PKGS[@]}): ${PKGS[*]}"

"${APT[@]}" update
# --download-only：只下载（含依赖），不安装、不跑 arm64 程序
"${APT[@]}" install -y --download-only "${PKGS[@]}"

shopt -s nullglob
debs=("$WORKDIR"/var/cache/apt/archives/*.deb)
[ ${#debs[@]} -gt 0 ] || { echo "No debs downloaded"; exit 1; }

# 合并进 apt-offline（保留已有）
cp -f "${debs[@]}" "$OUT/"
# 清掉 apt 临时索引，避免误提交
rm -rf "$OUT"/lists "$OUT"/partial "$OUT"/lock 2>/dev/null || true

echo "Done. Offline deb count: $(find "$OUT" -maxdepth 1 -name '*.deb' | wc -l)"
du -sh "$OUT"
echo "Next: ./build.sh rootfs  (upgrade.sh will prefer these debs)"
