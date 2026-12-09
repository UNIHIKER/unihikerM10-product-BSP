#!/bin/bash
# 用 Rockchip rk_ddrbin_tool 从官方 DDR 模板生成 uart0 早期 log 的 ddr.bin
# 工具: tools/linux/rk_ddrbin_tool（见 ToolsRelease.txt）
#
# 与 UNIHIKER/rkbin 对齐：优先 uart2_m1 v2.11 作模板。
# 若板级 loader 已直接使用现成 uart0_m0_emmc_sd_*.bin，可跳过生成。

set -e
source "$(dirname "$0")/build-env.sh"
source "$(dirname "$0")/build-helper.sh"

DDR_TOOL_DIR="$RK_SDK_DIR/tools/linux/rk_ddrbin_tool"
DDR_TOOL="$DDR_TOOL_DIR/resource/tools/ddrbin_tool"
BIN33="$RK_RKBIN_DIR/bin/rk33"

# 模板：新 rkbin 为 v2.11；兼容旧树 v2.10
if [ -f "$BIN33/rk3308_ddr_589MHz_uart2_m1_v2.11.bin" ]; then
	BASE_DDR="$BIN33/rk3308_ddr_589MHz_uart2_m1_v2.11.bin"
	OUT_DDR="$BIN33/rk3308_ddr_589MHz_uart0_m0_v2.11.bin"
elif [ -f "$BIN33/rk3308_ddr_589MHz_uart2_m1_v2.10.bin" ]; then
	BASE_DDR="$BIN33/rk3308_ddr_589MHz_uart2_m1_v2.10.bin"
	OUT_DDR="$BIN33/rk3308_ddr_589MHz_uart0_m0_v2.10.bin"
else
	BASE_DDR=""
	OUT_DDR=""
fi

STOCK_UART0="$BIN33/rk3308_ddr_589MHz_uart0_m0_emmc_sd_v2.10.bin"
PARAM_SRC="$RK_CHIP_DIR/ddrbin_param_uart0.txt"
WORK="$RK_OUTDIR/ddrbin-work"
GEN_MERGED="$WORK/gen_param_merged.txt"

message "========== Generate uart0 DDR bin (ddrbin_tool) =========="

# 板级 INI 若已指向现成 emmc_sd UART0，不必再生成自定义 bin
if [ -z "$BASE_DDR" ]; then
	if [ -f "$STOCK_UART0" ]; then
		notice "No uart2 template but $STOCK_UART0 exists; skipping custom generation"
		finish_build mk-ddr-uart0
		exit 0
	fi
	fatal "Missing DDR template (uart2_m1 v2.11/v2.10) and no $STOCK_UART0"
fi

if [ ! -x "$DDR_TOOL" ]; then
	if [ -f "$RK_SDK_DIR/tools/linux/rk_ddrbin_tool_V1.01.7z" ]; then
		notice "Extracting rk_ddrbin_tool_V1.01.7z ..."
		mkdir -p "$DDR_TOOL_DIR"
		run_cmd 7z x -y -o"$DDR_TOOL_DIR/.." \
			"$RK_SDK_DIR/tools/linux/rk_ddrbin_tool_V1.01.7z"
		mv "$DDR_TOOL_DIR/.."/rk_ddrbin_tool_for_ubuntu_V1.01/* "$DDR_TOOL_DIR/" 2>/dev/null || true
		chmod +x "$DDR_TOOL"
	else
		if [ -f "$STOCK_UART0" ]; then
			notice "No ddrbin_tool; using $STOCK_UART0; skipping custom generation"
			finish_build mk-ddr-uart0
			exit 0
		fi
		fatal "Missing $DDR_TOOL; install tools/linux/rk_ddrbin_tool_V1.01.7z"
	fi
fi

[ -f "$PARAM_SRC" ] || fatal "Missing $PARAM_SRC"

mkdir -p "$WORK"
notice "Template: $BASE_DDR -> $OUT_DDR"
"$DDR_TOOL" -g "$WORK/gen_base.txt" "$BASE_DDR" >/dev/null
python3 - "$WORK/gen_base.txt" "$PARAM_SRC" "$GEN_MERGED" <<'PY'
import sys
from pathlib import Path

def load(path):
    d = {}
    for line in Path(path).read_text().splitlines():
        line = line.strip()
        if not line or line.startswith("start"):
            continue
        if "=" not in line:
            continue
        k, v = line.split("=", 1)
        d[k.strip()] = v.strip()
    return d

base = load(sys.argv[1])
uart = load(sys.argv[2])
base.update(uart)
out = ["start tag=0x12345678"]
for k, v in base.items():
    out.append(f"{k}={v}")
out.append("end")
Path(sys.argv[3]).write_text("\n".join(out) + "\n")
PY

cp -f "$BASE_DDR" "$OUT_DDR"
run_cmd "$DDR_TOOL" "$GEN_MERGED" "$OUT_DDR"
notice "Generated: $OUT_DDR"
"$DDR_TOOL" -g "$WORK/gen_verify.txt" "$OUT_DDR" >/dev/null
grep -E '^uart id|^uart iomux|^ddr3_freq' "$WORK/gen_verify.txt" || true

finish_build mk-ddr-uart0
