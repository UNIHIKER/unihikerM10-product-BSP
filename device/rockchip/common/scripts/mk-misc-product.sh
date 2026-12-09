#!/bin/bash
# Generate misc.img（48KB，与 RK SDK 一致）

set -e
source "$(dirname "$0")/build-env.sh"
source "$(dirname "$0")/build-helper.sh"

DST="$RK_FIRMWARE_DIR/misc.img"

# 出厂状态：misc 必须为全 0（Android BCB normal boot）
# rockdev/image/misc.img 含 "boot-recovery/--wipe_all" 命令，
# 会被 U-Boot 解析为强制进 recovery，禁止使用。
rm -f "$DST"
truncate -s 48k "$DST"
notice "Generated blank misc.img (48KB, normal boot)"

finish_build mk-misc
