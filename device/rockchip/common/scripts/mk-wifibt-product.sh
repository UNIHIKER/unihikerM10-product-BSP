#!/bin/bash
# 在内核编译阶段生成 rootfs 要导入的 ko，只写入 rootfs/product/modules。
# 打 rootfs 时不再编译，由 resource.sh / mk-rootfs-product.sh 把该目录拷进系统。
# - 内核配置为 =m 的模块
# - 外置驱动：RTL8723DS、Realtek HCI UART（hci_uart.ko）
# ns2009 已编进内核 (CONFIG_TOUCHSCREEN_NS2009=y)，不作为模块编译。
# FORCE_WIFIBT_BUILD=1 强制重编外置驱动。

set -e
source "$(dirname "$0")/build-env.sh"
source "$(dirname "$0")/build-helper.sh"

export ARCH=arm64
export CROSS_COMPILE="$RK_CROSS_COMPILE"

# recovery 在同一棵源码树上用另一份配置编译，编完只换回 .config，
# vmlinux、Module.symvers 和生成的头文件仍是 recovery 的。外置驱动按它们编，
# sk_buff 等结构体的布局会和 boot 内核对不上。这里先回到 boot 配置。
"$RK_SCRIPTS_DIR/apply-board-config.sh" kernel

if [ ! -f "$RK_KERNEL_DIR/scripts/module.lds" ]; then
	message "Preparing out-of-tree kernel module build..."
	make -C "$RK_KERNEL_DIR" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" modules_prepare
fi

KVER="$(make -C "$RK_KERNEL_DIR" -s kernelrelease)"
[ -n "$KVER" ] || fatal "Cannot get kernel version"

MOD_ROOT="$RK_BUILD_IMAGE_DIR/modules/${KVER}/kernel"
mkdir -p "$MOD_ROOT"

skip_intree() {
	case "$1" in
		drivers/wifi/RTL8723DS.ko|drivers/bluetooth/hci_uart.ko|drivers/touch/ns2009.ko)
			return 0
			;;
	esac
	return 1
}

install_ko() {
	local src="$1" rel="$2"
	local prod="$MOD_ROOT/$rel"
	local staged

	mkdir -p "$(dirname "$prod")"
	staged="$(mktemp)"
	cp -f "$src" "$staged"
	"${CROSS_COMPILE}strip" --strip-unneeded "$staged" 2>/dev/null || true
	cp -f "$staged" "$prod"
	rm -f "$staged"
	notice "Written $prod"
}

ko_matches_kernel() {
	local ko="$1"
	[ -f "$ko" ] || return 1
	strings "$ko" | grep -q "vermagic=${KVER} "
}

# vermagic 只有版本号和几个大开关。sk_buff 等结构体的布局还取决于 NF_CONNTRACK 之类的配置，
# 配置变了 vermagic 不变，旧模块照样能加载，但读到的字段是错的，所以另外按内核配置判断。
STAMP_DIR="$RK_OUTDIR/wifibt-kconfig"
mkdir -p "$STAMP_DIR"

need_external() {
	local srcdir="$1" dest="$2" stamp="$3"
	[ "${FORCE_WIFIBT_BUILD:-0}" = "1" ] && return 0
	ko_matches_kernel "$dest" || return 0
	[ "$(cat "$stamp" 2>/dev/null)" = "$KCONFIG_MD5" ] || return 0
	[ -n "$(find "$srcdir" -type f \
		\( -name '*.c' -o -name '*.h' -o -name '*.mk' -o -name 'Makefile' \) \
		-newer "$dest" -print -quit)" ]
}

# vmlinux 一起编：modpost 用它的导出符号。树已经是 boot 状态时几乎不花时间。
message "Building in-kernel modules (kernel $KVER)..."
make -C "$RK_KERNEL_DIR" -j"$(kernel_make_jobs)" \
	ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" vmlinux modules

# make modules 会按当前 .config 刷新 auto.conf，外置模块和它对齐
KCONFIG_MD5="$(md5sum "$RK_KERNEL_DIR/include/config/auto.conf" | awk '{print $1}')"

updated=0
while IFS= read -r rel; do
	skip_intree "$rel" && continue
	[ -f "$RK_KERNEL_DIR/$rel" ] || fatal "modules.order lists $rel but kernel did not build it"
	install_ko "$RK_KERNEL_DIR/$rel" "$rel"
	updated=$((updated + 1))
done < "$RK_KERNEL_DIR/modules.order"

kept=0
while IFS= read -r rel; do
	skip_intree "$rel" && continue
	grep -qxF "$rel" "$RK_KERNEL_DIR/modules.order" && continue
	kept=$((kept + 1))
	warning "Current kernel config did not build $rel; keeping existing file in product/modules"
done < <(find "$MOD_ROOT" -type f -name '*.ko' -printf '%P\n')
message "Kernel modules in product/modules: updated ${updated}, kept ${kept}"

build_external() {
	local name="$1" srcdir="$2" built_name="$3" rel="$4"
	shift 4
	local dest="$MOD_ROOT/$rel"
	local stamp="$STAMP_DIR/$built_name"
	if need_external "$srcdir" "$dest" "$stamp"; then
		message "Building ${name}..."
		# 旧配置编出的 .o 不能复用
		find "$srcdir" \( -name '*.o' -o -name '.*.cmd' -o -name '*.ko' \) -delete
		"$@"
		[ -f "$srcdir/$built_name" ] || fatal "Build did not produce $srcdir/$built_name"
		ko_matches_kernel "$srcdir/$built_name" || \
			fatal "$built_name  vermagic is not ${KVER}"
		install_ko "$srcdir/$built_name" "$rel"
		echo "$KCONFIG_MD5" > "$stamp"
	else
		message "${name} already matches kernel ${KVER}, skip build"
	fi
	ko_matches_kernel "$dest" || fatal "$dest is not a module for kernel ${KVER}"
}

build_external "RTL8723DS.ko" \
	"$RK_SDK_DIR/external/rkwifibt/drivers/rtl8723ds" \
	RTL8723DS.ko drivers/wifi/RTL8723DS.ko \
	make -C "$RK_SDK_DIR/external/rkwifibt/drivers/rtl8723ds" -j"$(kernel_make_jobs)" \
		ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" \
		KSRC="$RK_KERNEL_DIR" modules

build_external "hci_uart.ko" \
	"$RK_SDK_DIR/external/rkwifibt/drivers/bluetooth_uart_driver" \
	hci_uart.ko drivers/bluetooth/hci_uart.ko \
	make -C "$RK_KERNEL_DIR" -j"$(kernel_make_jobs)" \
		ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" \
		M="$RK_SDK_DIR/external/rkwifibt/drivers/bluetooth_uart_driver" modules

finish_build mk-wifibt
