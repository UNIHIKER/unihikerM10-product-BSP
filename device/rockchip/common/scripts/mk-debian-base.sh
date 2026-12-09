#!/bin/bash
# 第一阶段：没有 unihiker-bookworm-base-arm64.tar.gz 时做 live-build。
# 解压和产品定制是第二阶段，用 ./build.sh rootfs。

set -e
source "$(dirname "$0")/build-env.sh"
source "$(dirname "$0")/build-helper.sh"

require_cmd sudo
cd "$RK_DEBIAN_DIR"
run_cmd ./mk-rootfs.sh

notice "Base tarball: $RK_DEBIAN_DIR/unihiker-bookworm-base-arm64.tar.gz"
notice "Next: product stage and pack: ./build.sh rootfs"
finish_build mk-debian-base
