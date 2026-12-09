#!/bin/bash -e
# 第一阶段。只保证 unihiker-bookworm-base-arm64.tar.gz 存在。
# 解压、用户、字体和之后的产品定制由产品阶段调用 mk-rootfs-prepare.sh。

cd "$(dirname "$0")"

TARBALL="unihiker-bookworm-base-arm64.tar.gz"
if [ -e "$TARBALL" ]; then
	echo "Base tarball exists, skip stage 1: $(realpath "$TARBALL")"
	exit 0
fi

echo "No $TARBALL; running live-build"
./mk-base-debian.sh
[ -e "$TARBALL" ] || {
	echo "Stage 1 finished but $TARBALL still missing"
	exit 1
}
echo "Stage 1 complete: $(realpath "$TARBALL")"
