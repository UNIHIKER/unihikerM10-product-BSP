#!/bin/bash

export tiny=false
export DEBIAN_FRONTEND=noninteractive
export APT_LISTCHANGES_FRONTEND=none
export cacheAll=false
set -x

# 宿主机若配置了失效代理，chroot 内 pip/apt 会 ProxyError；默认直连清华源
unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY all_proxy ALL_PROXY
export http_proxy= https_proxy= HTTP_PROXY= HTTPS_PROXY= all_proxy= ALL_PROXY=

# 产品已改过的配置文件（如 /etc/dhcp/dhcpd.conf）遇包升级时保留本地版，避免卡在 Y/N 提示
mkdir -p /etc/apt/apt.conf.d
cat > /etc/apt/apt.conf.d/99rk-force-conf <<'APTCONF'
Dpkg::Options {
	"--force-confdef";
	"--force-confold";
};
APTCONF

# qemu-user 下 apt-get 易 SIGSEGV；优先用宿主机预拉的 bookworm/arm64 .deb。
# 默认：先离线池，缺再在线兜底。请先 ./scripts/packages/fetch.sh 拉齐 packages/。
# 维护人员本地再生池：./rootfs/product/fetch-apt-offline.sh / fetch-pip*-offline.sh
# 禁止在线兜底（纯离线）：RK_OFFLINE=1
APT_OFFLINE="/media/packages/apt-offline"
PIP311_OFFLINE="/media/packages/pip311-offline"
PIP312_OFFLINE="/media/packages/pip312-offline"
_APT_OFFLINE_APPLIED=0
ALLOW_ONLINE=1
[ "${RK_OFFLINE:-0}" = "1" ] && ALLOW_ONLINE=0
# 兼容旧开关：显式 RK_ALLOW_ONLINE=0 也视为禁止在线
[ "${RK_ALLOW_ONLINE:-}" = "0" ] && ALLOW_ONLINE=0

_apply_apt_offline_pool() {
	[ "$_APT_OFFLINE_APPLIED" = "1" ] && return 0
	[ -d "$APT_OFFLINE" ] || return 1
	local debs=()
	shopt -s nullglob
	debs=("$APT_OFFLINE"/*.deb)
	shopt -u nullglob
	[ ${#debs[@]} -gt 0 ] || return 1
	echo "Applying apt-offline pool (${#debs[@]} debs)..."
	DEBIAN_FRONTEND=noninteractive dpkg -i "${debs[@]}" || true
	DEBIAN_FRONTEND=noninteractive apt-get install -y -f --allow-downgrades || true
	_APT_OFFLINE_APPLIED=1
	return 0
}

# 用法同 apt-get install -y：先离线池，再在线兜底（RK_OFFLINE=1 时不在线）
apt_install() {
	local p missing=()
	if _apply_apt_offline_pool; then
		missing=()
		for p in "$@"; do
			dpkg -s "$p" >/dev/null 2>&1 || missing+=("$p")
		done
		if [ ${#missing[@]} -eq 0 ]; then
			echo "apt-offline satisfied: $*"
			return 0
		fi
		echo "apt-offline missing after pool: ${missing[*]}"
		if [ "$ALLOW_ONLINE" != "1" ]; then
			echo "Error: required apt package(s) not in offline pool: ${missing[*]}" >&2
			echo "Hint: refresh apt-offline / ./scripts/packages/fetch.sh (or unset RK_OFFLINE)" >&2
			exit 1
		fi
		echo "trying online apt for ${missing[*]}"
	elif [ "$ALLOW_ONLINE" != "1" ]; then
		echo "Error: apt-offline pool missing or empty ($APT_OFFLINE); cannot install: $*" >&2
		echo "Hint: ./scripts/packages/fetch.sh  (or unset RK_OFFLINE)" >&2
		exit 1
	fi
	if DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"; then
		return 0
	fi
	echo "Warning: apt install failed: $*"
	return 0
}

# 产品定制开始前：确认 Release/fetch 落地的关键离线资产存在
require_offline_file() {
	local f="$1"
	if [ ! -f "$f" ]; then
		echo "Error: missing offline file: $f" >&2
		echo "Hint: from SDK root run ./scripts/packages/fetch.sh" >&2
		exit 1
	fi
}

preflight_offline_packages() {
	echo "Preflight: checking offline packages under /media/packages ..."
	require_offline_file "/media/packages/pyenv-offline.tar.gz"
	require_offline_file "/media/packages/python-3.12.unihiker.tar.gz"
	require_offline_file "/media/packages/SIoT042.tar.gz"
	require_offline_file "$PIP312_OFFLINE/unihiker-0.0.30.1-py3-none-any.whl"
	require_offline_file "$PIP312_OFFLINE/pinpong-0.6.3.2.tar.gz"
	if ! find "$PIP312_OFFLINE" -maxdepth 1 -name 'tensorflow-*.whl' -print -quit | grep -q .; then
		echo "Error: missing tensorflow wheel under $PIP312_OFFLINE" >&2
		echo "Hint: ./scripts/packages/fetch.sh" >&2
		exit 1
	fi
	if ! find "$PIP311_OFFLINE" -maxdepth 1 \( -name '*.whl' -o -name '*.tar.gz' -o -name '*.zip' \) -print -quit | grep -q .; then
		echo "Error: pip311-offline has no wheels/sdists: $PIP311_OFFLINE" >&2
		exit 1
	fi
	if ! find "$PIP312_OFFLINE" -maxdepth 1 -name '*.whl' -print -quit | grep -q .; then
		echo "Error: pip312-offline has no wheels: $PIP312_OFFLINE" >&2
		exit 1
	fi
	shopt -s nullglob
	local debs=("$APT_OFFLINE"/*.deb)
	shopt -u nullglob
	if [ ${#debs[@]} -eq 0 ]; then
		echo "Error: apt-offline has no .deb files: $APT_OFFLINE" >&2
		echo "Hint: ./scripts/packages/fetch.sh  (or fetch-apt-offline.sh then repack)" >&2
		exit 1
	fi
	echo "Preflight OK (apt debs=${#debs[@]}, online_fallback=$ALLOW_ONLINE)"
}

preflight_offline_packages

if [ -z "$1" ]; then
    echo "upgrade all"
    tiny=false
else
    echo "upgrade tiny"
    tiny=true
fi

add_line_if_not_exist () {
    grep -qxF "$1" "$2" || echo "$1" >> "$2"
}

function escape_slashes {
    sed 's/\//\\\//g' 
}

function replace_line {
  local OLD_LINE_PATTERN=$1; shift
  local NEW_LINE=$1; shift
  local FILE=$1
  local OLD=$(echo "${OLD_LINE_PATTERN}" | escape_slashes)
  local NEW=$(echo "${NEW_LINE}" | escape_slashes)
  # FIX: No space after the option i.
  sed -i.bak '/'"${OLD}"'/s/.*/'"${NEW}"'/' "${FILE}"
  mv "${FILE}.bak" /tmp/
}

check_md5() {
  local file_path=$1
  local expected_md5=$2
  local file_md5=$(md5sum $file_path | awk '{ print $1 }')
  if [ "$file_md5" != "$expected_md5" ]; then
    echo -e "error: md5 is not equal! Error at File: $file_path"
    exit 1
  fi
}
if [ $tiny = false ];then
# modules dependencies。find 可能列出多份，逐个覆盖，避免 cp 把后一个文件当成目录。
install_module_index() {
  local name="$1"
  local src="resource/$name"
  local dest
  [ -f "$src" ] || return 0
  dest=$(find /lib/modules /usr/lib/modules -name "$name" 2>/dev/null | head -1)
  if [ -n "$dest" ]; then
    cp -f "$src" "$dest"
  else
    echo "Warning: $name not in system yet; will overlay after kernel modules are imported"
  fi
}
install_module_index modules.dep
install_module_index modules.dep.bin
install_module_index modules.order
dpkg -i /opt/unihiker/out/*

# ko
add_line_if_not_exist 'usb_f_rndis' /etc/modules
add_line_if_not_exist 'usb_f_ecm' /etc/modules
# ns2009 已内置内核 (CONFIG_TOUCHSCREEN_NS2009=y)，无需 modprobe
add_line_if_not_exist 'RTL8723DS' /etc/modules

mkdir -p /var/cache/apt/archives/partial
chmod 755 /var/cache/apt/archives/partial
echo "none /dev/pts devpts defaults 0 0" >> /etc/fstab
if [ "$ALLOW_ONLINE" = "1" ]; then
  apt-get update || echo "Warning: apt-get update failed; offline pool may still work"
else
  echo "Skipping apt-get update (RK_OFFLINE=1); relying on apt-offline pool"
fi

# locale
apt_install locales
sed -i '/# en_US.UTF-8 UTF-8/c\en_US.UTF-8 UTF-8' /etc/locale.gen
sed -i '/# zh_CN.UTF-8 UTF-8/c\zh_CN.UTF-8 UTF-8' /etc/locale.gen
locale-gen
update-locale "LANG=zh_CN.UTF-8"
dpkg-reconfigure --frontend noninteractive locales

# 构建阶段 pip：由宿主机传入 RK_MIRROR / RK_PIP_*（默认官方）
PIP_BUILD_INDEX="${RK_PIP_INDEX_URL:-${PIP_INDEX_URL:-https://pypi.org/simple}}"
PIP_BUILD_TRUSTED="${RK_PIP_TRUSTED_HOST:-${PIP_TRUSTED_HOST:-}}"
mkdir -p ~/.pip ~/.config/pip
{
  echo "[global]"
  echo "index-url = ${PIP_BUILD_INDEX}"
  echo "proxy ="
  if [ -n "$PIP_BUILD_TRUSTED" ]; then
    echo "trusted-host = ${PIP_BUILD_TRUSTED}"
  fi
} > ~/.pip/pip.conf
cp -f ~/.pip/pip.conf ~/.config/pip/pip.conf
cp -f ~/.pip/pip.conf /etc/pip.conf
echo "Build pip index: $PIP_BUILD_INDEX (RK_MIRROR=${RK_MIRROR:-unset})"

add_line_if_not_exist 'export HOME=/root' /etc/bash.bashrc
add_line_if_not_exist 'export USER=root' /etc/bash.bashrc
source /etc/bash.bashrc
# 仅供 chroot 编包时 apt 解析；脚本末尾会改成交 NetworkManager，不固化进镜像
add_line_if_not_exist 'nameserver 8.8.8.8' /etc/resolv.conf
add_line_if_not_exist 'nameserver 114.114.114.114' /etc/resolv.conf
# apt 依赖（一律走 apt_install → 离线池；缺包默认失败）
apt_install python3-pip
apt_install wget
apt_install nano apt-utils unzip cmake
apt_install p7zip-full
apt_install zip
apt_install bridge-utils isc-dhcp-server
# NetworkManager 热点的共享模式靠 dnsmasq 分地址、nft 做 NAT
apt_install dnsmasq-base nftables iw
apt_install shc
apt_install fonts-dejavu-core fonts-noto-cjk xorg xserver-xorg-video-fbdev \
  xserver-xorg-input-libinput \
  xfonts-intl-chinese fonts-wqy-zenhei xfwm4 x11-utils
apt_install curl python3 python3-dev python3-distutils build-essential
apt_install git
apt_install python3-tk
# netifaces 无 PyPI aarch64 轮子；系统 python3.11 用 Debian 包，避免 qemu chroot 编译
apt_install python3-netifaces
apt_install wpasupplicant
apt_install samba tigervnc-scraping-server tightvncserver
# iperf3 由 live-build 基础包（unihiker.list.chroot）预装；这里只关自启，测速时手动启动。
# websockify 仅产品层需要（Mind+V2 远程桌面转发）。
apt_install websockify
if [ "$(dpkg-query -W -f='${Status}' iperf3 2>/dev/null)" != 'install ok installed' ]; then
  echo "Error: iperf3 missing from base rootfs (expected via live-build package list)" >&2
  exit 1
fi
if [ "$(dpkg-query -W -f='${Status}' websockify 2>/dev/null)" != 'install ok installed' ]; then
  echo "Error: required product package websockify is not installed" >&2
  exit 1
fi
systemctl disable iperf3.service || exit 1
apt_install exfat-fuse exfatprogs
apt_install stm32flash
apt_install ntfs-3g
apt_install usbutils
# v4l2-ctl 等摄像头工具。用 bookworm 自己的版本，与系统已装的 libv4l-0 匹配
apt_install v4l-utils
apt_install graphviz
apt_install libzbar0
apt_install xrdp
apt_install isc-dhcp-client isc-dhcp-common iputils-ping

# 常用工具：邮件（轻量 MTA）、GnuPG、file、killall/pstree、pkexec
apt_install exim4-daemon-light gnupg gpg file psmisc policykit-1
# bookworm 上 pkexec 可能独立成包，也可能已由 policykit-1 提供
if ! command -v pkexec >/dev/null 2>&1; then
  apt_install pkexec
fi
# LLVM/Clang：bookworm 源无 llvm-7，装默认元包（多为 14）
apt_install clang llvm

# pip 相关系统库
apt_install alsa-utils libc6 libglib2.0-dev libcurl4-gnutls-dev librtmp-dev \
  python3-wxgtk4.0 python3-pyqt5
apt_install libasound2-dev portaudio19-dev libportaudio2 libportaudiocpp0 \
  libbluetooth-dev bluez pulseaudio-module-bluetooth pulseaudio
apt_install sox libsox-fmt-all

# pyboardUI/pyboardWeb/Jupyter → 系统 python3.11；离线池见 PIP311_OFFLINE（fetch.sh）
echo "Installing pyboardUI/pyboardWeb/Jupyter deps into python3.11..."
_pip311_has_wheels() {
  [ -d "$PIP311_OFFLINE" ] || return 1
  find "$PIP311_OFFLINE" -maxdepth 1 \( -name '*.whl' -o -name '*.tar.gz' -o -name '*.zip' \) -print -quit | grep -q .
}
pip311() {
  local pkg="$1"
  local name="${pkg%%[<>=!]*}"
  # qemu-user 常在 pip 成功退出后 SIGABRT；用 pip show 判断是否其实已装上
  _pip311_ok() {
    python3.11 -m pip show "$name" >/dev/null 2>&1
  }
  if _pip311_has_wheels; then
    if python3.11 -m pip install --break-system-packages --no-index --find-links "$PIP311_OFFLINE" "$pkg" \
      || _pip311_ok; then
      return 0
    fi
    echo "Offline miss for $pkg; trying online..."
    if [ "$ALLOW_ONLINE" != "1" ]; then
      echo "Error: pip311 offline install failed: $pkg (RK_OFFLINE=1)" >&2
      exit 1
    fi
  elif [ "$ALLOW_ONLINE" != "1" ]; then
    echo "Error: pip311-offline empty; cannot install $pkg (RK_OFFLINE=1)" >&2
    exit 1
  fi
  if python3.11 -m pip install --break-system-packages "$pkg" || _pip311_ok; then
    return 0
  fi
  echo "Warning: pip311 install failed: $pkg"
}
if [ -f "$PIP311_OFFLINE/requirements.txt" ] && _pip311_has_wheels; then
  echo "Batch offline install python3.11: $PIP311_OFFLINE"
  python3.11 -m pip install --break-system-packages --no-index --find-links "$PIP311_OFFLINE" \
    -r "$PIP311_OFFLINE/requirements.txt" \
    || echo "Warning: python3.11 batch offline install had failures; installing per package below"
fi
pip311 psutil
pip311 flask
# netifaces → 上文 apt python3-netifaces（勿 pip 源码编译）
pip311 waitress
pip311 ttkbootstrap
pip311 flask_cors
pip311 python-periphery
pip311 Cython
pip311 packaging
pip311 Pillow
# 经典 Notebook 6。Notebook 7 基于 JupyterLab，在 RK3308 上启动和打开页面都很慢
pip311 "notebook<7"

# 其他库安装到 python3.12 虚拟环境（稍后创建）
echo "Other libraries will go into the python3.12 venv..."

# 注意：以下库将安装到 python3.12 虚拟环境（在创建虚拟环境后安装）
# 这些库的安装将在创建 python3.12 虚拟环境后进行

# dont know
#theme change
mkdir -p ~/.themes/vacui/xfwm4/
touch ~/.themes/vacui/xfwm4/themerc
mkdir -p ~/.config/xfce4/xfconf/xfce-perchannel-xml/
cp /media/resource/xfwm4.xml ~/.config/xfce4/xfconf/xfce-perchannel-xml/

add_line_if_not_exist 'export DISPLAY=:0' /root/.bashrc

#font：中文 UI 用思源黑体（Debian fonts-noto-cjk → Noto Sans CJK SC，OFL-1.1）
# Segment7 仍为界面数字字体（OFL-1.1）
cp /media/resource/Segment7-4Gml.otf /usr/share/fonts/truetype/
fc-cache -f >/dev/null 2>&1 || true

cp /media/resource/turtle.cfg /usr/lib/python3.11/


# dhcpd：只服务 USB 网桥 br0。p2p0 热点由 NetworkManager + dnsmasq 分地址。
# 切勿下发 option routers / 板子 DNS：否则 Mac/Windows 会把默认路由/DNS 指到
# 10.1.2.3，USB 一插电脑就「没网」（WiFi 仍连着但流量走 USB）。
cat > /etc/default/isc-dhcp-server << 'EOF'
INTERFACESv4="br0"
INTERFACESv6=""
EOF
cat > /etc/dhcp/dhcpd.conf << 'EOF'
authoritative;
subnet 10.1.2.0 netmask 255.255.255.0 {
  range 10.1.2.101 10.1.2.200;
  # 仅分配 10.1.2.0/24 地址，不宣告默认网关、不篡改主机 DNS
  host br0 {
    fixed-address 10.1.2.3;
  }
}
EOF


###############################################service file################################################
# ether.service
tee /etc/systemd/system/ether.service << 'EOM'
[Unit]
Description=A description for your custom service goes here

[Service]
Type=simple
User=root
Group=root
ExecStart=/bin/bash -c '/opt/unihiker/startEther.sh.x'

[Install]
WantedBy=multi-user.target
EOM

# startEther.sh
rm /opt/unihiker/mac.conf
tee /opt/unihiker/startEther.sh << 'EOM'
#!/bin/bash

while ! ip addr show wlan0 | grep 'link/ether' > /dev/null; do sleep 0.5; done;

MAC=$(ip addr show wlan0 | grep link/ether | awk '{print $2}')

if ! [ -e /opt/unihiker/mac.conf ]; then
	echo $MAC > /opt/unihiker/mac.conf
fi

MAC=`cat /opt/unihiker/mac.conf`

echo $MAC | grep -E "[0-7]$" && MAC_WIN_HOST=${MAC%?}8 || MAC_WIN_HOST=${MAC%?}0
echo $MAC | grep -E "[0-7]$" && MAC_WIN_DEV=${MAC%?}9 || MAC_WIN_DEV=${MAC%?}1
echo $MAC | grep -E "[0-7]$" && MAC_LINUX_HOST=${MAC%?}a || MAC_LINUX_HOST=${MAC%?}2
echo $MAC | grep -E "[0-7]$" && MAC_LINUX_DEV=${MAC%?}b  || MAC_LINUX_DEV=${MAC%?}3
echo $MAC | grep -E "[0-7]$" && MAC_BLUETOOTH=${MAC%?}c  || MAC_BLUETOOTH=${MAC%?}4
echo $MAC_BLUETOOTH > /opt/bdaddr

cd /sys/kernel/config/usb_gadget
mkdir g1
cd g1
echo 0x0525 >idVendor
echo 0xa4a2 >idProduct
echo 0x0100 > bcdDevice
echo 0x0200 > bcdUSB
echo 0xEF > bDeviceClass
echo 0x02 > bDeviceSubClass
echo 0x01 > bDeviceProtocol
mkdir -p strings/0x409
echo "dfrobot20200928" > strings/0x409/serialnumber
echo "dfrobot" > strings/0x409/manufacturer
echo "unihiker" > strings/0x409/product
mkdir -p configs/c.2/strings/0x409
echo "Config 1: RNDIS network" > configs/c.2/strings/0x409/configuration
echo 250 > configs/c.2/MaxPower
echo 0x80 > configs/c.2/bmAttributes
mkdir -p functions/rndis.usb0
echo $MAC_WIN_HOST > functions/rndis.usb0/host_addr
echo $MAC_WIN_DEV > functions/rndis.usb0/dev_addr
mkdir -p os_desc
echo 1 > os_desc/use
echo 0xbc > os_desc/b_vendor_code
echo MSFT100 > os_desc/qw_sign
mkdir -p functions/rndis.usb0/os_desc/interface.rndis
echo RNDIS > functions/rndis.usb0/os_desc/interface.rndis/compatible_id
echo 5162001 > functions/rndis.usb0/os_desc/interface.rndis/sub_compatible_id
ln -s functions/rndis.usb0 configs/c.2/
ln -s configs/c.2/ os_desc

mkdir configs/c.1
echo 250 > configs/c.1/MaxPower
mkdir configs/c.1/strings/0x409
echo "ECM" > configs/c.1/strings/0x409/configuration
mkdir functions/ecm.usb1
echo $MAC_LINUX_HOST > functions/ecm.usb1/host_addr
echo $MAC_LINUX_DEV > functions/ecm.usb1/dev_addr
ln -s functions/ecm.usb1 configs/c.1

UDC_DRIVER=$(ls /sys/class/udc | cut -f1 | head -n 1)
echo $UDC_DRIVER > UDC
ifconfig usb0 0.0.0.0 up
ifconfig usb1 0.0.0.0 up
brctl addbr br0
brctl addif br0 usb0 usb1
ifconfig br0 10.1.2.3 netmask 255.255.255.0 up
systemctl restart isc-dhcp-server
EOM

tee /etc/hosts << 'EOM'
127.0.0.1       localhost
::1             localhost ip6-localhost ip6-loopback
fe00::0         ip6-localnet
ff00::0         ip6-mcastprefix
ff02::1         ip6-allnodes
ff02::2         ip6-allrouters
127.0.1.1       unihiker
EOM

chmod 777 /opt/unihiker/startEther.sh

pushd /opt/unihiker
shc -r -f startEther.sh
rm startEther.sh.x.c
rm startEther.sh
popd

systemctl disable ether
systemctl enable ether
# overlay 的 usb-rndis-ether.service 会再创建同一个 g1 / br0
systemctl disable usb-rndis-ether.service 2>/dev/null || true
systemctl mask usb-rndis-ether.service 2>/dev/null || true
rm -f /etc/systemd/system/multi-user.target.wants/usb-rndis-ether.service
rm -f /usr/lib/systemd/system/multi-user.target.wants/usb-rndis-ether.service

# firstRun.service
# oneshot + Before=PyboardUI：首次配置跑完（含唯一一次自动 reboot）之前不启 UI，
# 避免语言页抢先出现、用户选语言触发的 reboot 打断 GD32/machine-id 等。
tee /etc/systemd/system/firstRun.service << 'EOM'
[Unit]
Description=First boot setup and GD32 firmware burn
DefaultDependencies=no
After=local-fs.target rockchip.service
Before=rc-local.service PyboardUI.service multi-user.target

[Service]
Type=oneshot
RemainAfterExit=yes
User=root
Group=root
ExecStart=/bin/bash /opt/unihiker/firstRun.sh

[Install]
WantedBy=multi-user.target
EOM

tee /opt/unihiker/firstRun.sh << 'EOM'
#!/bin/bash

log() { echo "[firstRun] $*"; logger -t firstRun "$*"; }

# 为 SIoT v2 生成每台设备独立的自签 TLS 材料（覆盖镜像里的示例密钥）。
regen_siot_tls() {
  local base="$1"
  local ssl="$base/ssl"
  [ -d "$ssl" ] || return 0
  command -v openssl >/dev/null 2>&1 || { log "openssl missing, skip SIoT TLS regen for $base"; return 0; }
  mkdir -p "$ssl/ca" "$ssl/server" "$ssl/client"
  local conf
  conf=$(mktemp)
  cat > "$conf" << 'CFG'
[req]
distinguished_name = req_distinguished_name
x509_extensions = v3_req
prompt = no
[req_distinguished_name]
CN = unihiker-siot-local
O = UNIHIKER
[v3_req]
basicConstraints = CA:FALSE
keyUsage = digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth, clientAuth
CFG
  openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout "$ssl/ca/ca.pem" -out "$ssl/ca/ca.pem" \
    -subj "/CN=unihiker-siot-ca/O=UNIHIKER" >/dev/null 2>&1 || true
  openssl req -newkey rsa:2048 -nodes \
    -keyout "$ssl/server/key.pem" -out "$ssl/server/req.pem" \
    -config "$conf" >/dev/null 2>&1 || true
  openssl x509 -req -in "$ssl/server/req.pem" -CA "$ssl/ca/ca.pem" -CAkey "$ssl/ca/ca.pem" \
    -CAcreateserial -out "$ssl/server/cert.pem" -days 3650 -extfile "$conf" -extensions v3_req \
    >/dev/null 2>&1 || true
  openssl req -newkey rsa:2048 -nodes \
    -keyout "$ssl/client/key.pem" -out "$ssl/client/req.pem" \
    -subj "/CN=unihiker-siot-client/O=UNIHIKER" >/dev/null 2>&1 || true
  openssl x509 -req -in "$ssl/client/req.pem" -CA "$ssl/ca/ca.pem" -CAkey "$ssl/ca/ca.pem" \
    -CAcreateserial -out "$ssl/client/cert.pem" -days 3650 >/dev/null 2>&1 || true
  rm -f "$ssl/server/req.pem" "$ssl/client/req.pem" "$ssl/ca/ca.srl" "$conf"
  chmod 600 "$ssl/server/key.pem" "$ssl/client/key.pem" 2>/dev/null || true
  log "regenerated SIoT TLS under $ssl"
}

if ! [ -e /opt/unihiker/firstRun ]; then
  # 必须在 rc.local 加载 pinpong 模块之前烧录。anaysis.py 读到版本 1.1 会跳过烧录。
  log "burn GD32 firmware"
  bash /root/.pyenv/versions/3.12.7/lib/python3.12/site-packages/pinpong/base/gd32/burn.sh
  log "burn GD32 firmware done, ret=$?"

  rm -f /etc/machine-id /var/lib/dbus/machine-id
  dbus-uuidgen --ensure=/etc/machine-id
  dbus-uuidgen --ensure
  # 制镜可能带入共享 host key；先删再生成，保证每台设备独立。
  rm -f /etc/ssh/ssh_host_*
  ssh-keygen -A
  #Disable pip version upgrade warning
  echo 'export PIP_DISABLE_PIP_VERSION_CHECK=1' >> ~/.bashrc

  regen_siot_tls /opt/unihiker/SIoT/SIoT_v2/SIoT2.0_cn
  regen_siot_tls /opt/unihiker/SIoT/SIoT_v2/SIoT2.0_en

  # 开发板默认口令提示（Samba/VNC/Jupyter 为实验室约定；勿暴露到不可信网络）
  cat > /opt/unihiker/SECURITY.txt << 'MOTD'
UNIHIKER M10: Jupyter has no token (lab convenience). Samba/VNC use documented defaults.
Use only on trusted networks; change Samba/VNC passwords before wider exposure.
SIoT TLS certs are device-local (regenerated on first boot).
MOTD
  cat /opt/unihiker/SECURITY.txt >> /etc/motd

  amixer sset Master 90%   >> /opt/unihiker/log
  depmod
  mkdir /data
  serial=$(grep -i serial /proc/cpuinfo | awk '{print $3}')
  HASH=$(echo -n "$serial" | sha256sum | awk '{print $1}' | tail -c 7)
  MAC_SUFFIX=$(echo "${HASH:0:2}:${HASH:2:2}:${HASH:4:2}" | tr '[:lower:]' '[:upper:]')
  MAC_ADDRESS="00:e0:4c:$MAC_SUFFIX"
  echo $MAC_ADDRESS > /data/wifimac.txt

  echo "DONE" > /opt/unihiker/firstRun
  sync
  log "first-boot setup done; rebooting once"
  # 整次烧录后仅此一次自动重启（rockchip.sh 不再 reboot）。
  # reboot 后 sleep：oneshot 未结束前 systemd 不会放行 After=firstRun 的 PyboardUI。
  /sbin/reboot || true
  sleep 3600
fi
EOM

rm /opt/unihiker/firstRun
rm /var/lib/NetworkManager/secret_key
chmod 777 /opt/unihiker/firstRun.sh
systemctl disable firstRun
systemctl enable firstRun
systemctl disable NetworkManager-wait-online.service

# 内存约 512MB：zram 256MB（高优先级）+ GPT swap 分区 512MB（低优先级兜底）。
# swap 在 parameter 里紧跟 recovery（PARTLABEL=swap，第 5 分区）。
# 优先与启动盘同盘：eMMC(mmcblk0) / TF(mmcblk1) / U 盘(sdX) / nvme；根为 overlay 时看 /boot 或 rootfs 分区。
# 不能用根上 /swapfile（overlay 上 swapon 会 EINVAL）。
tee /opt/unihiker/setup-zram-swap.sh << 'EOM'
#!/bin/bash
set -e
log() { echo "[setup-zram-swap] $*"; logger -t setup-zram-swap "$*" 2>/dev/null || true; }

disk_of_part() {
  # /dev/mmcblk0p7|/dev/nvme0n1p7 -> 去掉 pN；/dev/sda7 -> 去掉末尾数字
  local p="$1"
  case "$p" in
    /dev/mmcblk*p[0-9]*|/dev/nvme*p[0-9]*|/dev/loop*p[0-9]*)
      echo "$p" | sed -E 's/p[0-9]+$//'
      ;;
    /dev/sd[a-z]*[0-9]*|/dev/vd[a-z]*[0-9]*|/dev/xvd[a-z]*[0-9]*)
      echo "$p" | sed -E 's/[0-9]+$//'
      ;;
    *)
      return 1
      ;;
  esac
}

part5_on_disk() {
  local d="$1"
  case "$d" in
    /dev/mmcblk*|/dev/nvme*|/dev/loop*) echo "${d}p5" ;;
    /dev/sd*|/dev/vd*|/dev/xvd*)       echo "${d}5" ;;
    *) return 1 ;;
  esac
}

resolve_boot_disk() {
  local src disk cdev
  # 1) 真实块设备上的 / 、/boot（overlay 根时 / 往往是 overlay）
  for src in \
    "$(findmnt -n -o SOURCE / 2>/dev/null || true)" \
    "$(findmnt -n -o SOURCE /boot 2>/dev/null || true)"
  do
    case "$src" in
      overlay|none|"") continue ;;
    esac
    disk=$(disk_of_part "$src" 2>/dev/null) || continue
    [ -b "$disk" ] && { echo "$disk"; return 0; }
  done
  # 2) cmdline root=/dev/...
  src=$(sed -n 's/.*root=\([^ ]*\).*/\1/p' /proc/cmdline 2>/dev/null || true)
  case "$src" in
    /dev/*)
      disk=$(disk_of_part "$src" 2>/dev/null) || true
      [ -n "$disk" ] && [ -b "$disk" ] && { echo "$disk"; return 0; }
      ;;
  esac
  # 3) 已挂载的 PARTLABEL=rootfs（含 /media/mmcblk1p7 这类）
  for c in /dev/disk/by-partlabel/rootfs /dev/disk/by-partlabel/ROOTFS; do
    [ -e "$c" ] || continue
    cdev=$(readlink -f "$c")
    findmnt -n "$cdev" >/dev/null 2>&1 || continue
    disk=$(disk_of_part "$cdev" 2>/dev/null) || continue
    [ -b "$disk" ] && { echo "$disk"; return 0; }
  done
  return 1
}

# --- zram 256M，pri=100 ---
for _ in $(seq 1 30); do
  [ -e /dev/zram0 ] && break
  sleep 1
done
if [ -e /dev/zram0 ]; then
  if ! grep -q '^/dev/zram0 ' /proc/swaps 2>/dev/null; then
    echo 256M > /sys/block/zram0/disksize 2>/dev/null || true
    mkswap /dev/zram0 >/dev/null
    swapon /dev/zram0 -p 100
  fi
  log "zram0 on (pri=100)"
fi

# --- 去掉旧 overlay /swapfile ---
sed -i '\|^/swapfile[[:space:]]|d' /etc/fstab 2>/dev/null || true
rm -f /swapfile

root_disk=$(resolve_boot_disk || true)
root_src=$(findmnt -n -o SOURCE / 2>/dev/null || true)
boot_src=$(findmnt -n -o SOURCE /boot 2>/dev/null || true)

pick_swap_dev() {
  local cand dev c
  if [ -n "$root_disk" ]; then
    cand=$(part5_on_disk "$root_disk") || true
    [ -n "$cand" ] && [ -b "$cand" ] && { echo "$cand"; return 0; }
  fi
  # 同盘 PARTLABEL=swap（U 盘/TF/eMMC 都适用；多盘同名时只收同盘）
  for c in /dev/disk/by-partlabel/swap /dev/disk/by-partlabel/SWAP; do
    [ -e "$c" ] || continue
    dev=$(readlink -f "$c")
    [ -b "$dev" ] || continue
    if [ -n "$root_disk" ]; then
      case "$dev" in
        "$root_disk"*) ;;
        *) continue ;;
      esac
    fi
    echo "$dev"
    return 0
  done
  # 根盘未知：任意 PARTLABEL=swap
  for c in /dev/disk/by-partlabel/swap /dev/disk/by-partlabel/SWAP; do
    [ -e "$c" ] || continue
    dev=$(readlink -f "$c")
    [ -b "$dev" ] && { echo "$dev"; return 0; }
  done
  return 1
}

dev=$(pick_swap_dev) || { log "no swap partition found (root=$root_src boot=$boot_src disk=${root_disk:-?})"; exit 0; }
log "root=$root_src boot=$boot_src disk=${root_disk:-?} swap_dev=$dev"

blkid -o value -s TYPE "$dev" 2>/dev/null | grep -qx swap || mkswap "$dev" >/dev/null

# fstab 用 UUID，避免多盘同 PARTLABEL=swap 时挂错
uuid=$(blkid -o value -s UUID "$dev" 2>/dev/null || true)
sed -i '\|^PARTLABEL=[Ss][Ww][Aa][Pp][[:space:]]|d' /etc/fstab 2>/dev/null || true
sed -i '\|^/dev/mmcblk[0-9]*p5[[:space:]]|d' /etc/fstab 2>/dev/null || true
sed -i '\|^/dev/sd[a-z]*5[[:space:]]|d' /etc/fstab 2>/dev/null || true
sed -i '\|^/dev/nvme[0-9]*n[0-9]*p5[[:space:]]|d' /etc/fstab 2>/dev/null || true
if [ -n "$uuid" ]; then
  sed -i "\|^UUID=${uuid}[[:space:]]|d" /etc/fstab 2>/dev/null || true
  echo "UUID=${uuid} none swap sw,pri=10 0 0" >> /etc/fstab
else
  echo "$dev none swap sw,pri=10 0 0" >> /etc/fstab
fi

# 关掉其它分区 swap，只留同盘 + zram（覆盖 eMMC/TF/U 盘）
if [ -r /proc/swaps ]; then
  # shellcheck disable=SC2034
  while read -r swdev swtype rest; do
    [ "$swdev" = "Filename" ] && continue
    case "$swdev" in
      /dev/zram*|Filename|"") continue ;;
      "$dev") continue ;;
      /dev/*) swapoff "$swdev" 2>/dev/null || true ;;
    esac
  done < /proc/swaps
fi
swapon -p 10 "$dev" 2>/dev/null || true
log "partition swap on $dev (pri=10)"
EOM
chmod 755 /opt/unihiker/setup-zram-swap.sh

tee /etc/systemd/system/zram-setup.service << 'EOM'
[Unit]
Description=Set up zram (256M) and same-disk GPT swap (512M)
After=local-fs.target
Before=swap.target
DefaultDependencies=no

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/opt/unihiker/setup-zram-swap.sh

[Install]
WantedBy=multi-user.target
EOM
systemctl disable zram-setup.service 2>/dev/null || true
systemctl enable zram-setup.service

# 更愿意先用便宜的 zram
mkdir -p /etc/sysctl.d
cat > /etc/sysctl.d/99-unihiker-swappiness.conf << 'EOF'
vm.swappiness=80
EOF

# bluetoothStart.service
tee /etc/systemd/system/bluetoothStart.service << 'EOM'
[Unit]
Description=Turn on and load the Bluetooth device

[Service]
Type=simple
User=root
Group=root
ExecStart=/bin/bash -c '/opt/unihiker/bluetoothStart.sh'

[Install]
WantedBy=multi-user.target
EOM

tee /opt/unihiker/bluetoothStart.sh << 'EOM'
#!/bin/bash

echo 0 > /sys/class/rfkill/rfkill0/state
echo 0 > /proc/bluetooth/sleep/btwrite
sleep 0.5
echo 1 > /sys/class/rfkill/rfkill0/state
echo 1 > /proc/bluetooth/sleep/btwrite
sleep 0.5
kver=$(uname -r)
ko="/lib/modules/${kver}/kernel/drivers/bluetooth/hci_uart.ko"
if ! grep -q '^hci_uart ' /proc/modules; then
  if [ -f "$ko" ]; then
    insmod "$ko"
  else
    modprobe hci_uart
  fi
fi
rtk_hciattach -n -s 115200 /dev/ttyS4 rtk_h5

EOM

chmod 777 /opt/unihiker/bluetoothStart.sh
systemctl disable bluetoothStart.service
systemctl enable bluetoothStart.service
# overlay 的 bluetooth-start.service 会再占用 /dev/ttyS4
systemctl disable bluetooth-start.service 2>/dev/null || true
systemctl mask bluetooth-start.service 2>/dev/null || true
rm -f /etc/systemd/system/multi-user.target.wants/bluetooth-start.service
rm -f /etc/systemd/system/bluetooth.service.d/after-bluetooth-start.conf


# 板载 gpio-keys → 作为 X 键盘（keysym a/b），供 UI 与 pygame 示例共用
tee /etc/udev/rules.d/61-gpio-keys-keyboard.rules << 'EOM'
# 仅有 KEY_A/KEY_B 时 udev 默认不打 ID_INPUT_KEYBOARD，libinput 不会 MatchIsKeyboard。
ACTION=="add|change", KERNEL=="event*", ATTRS{name}=="gpio-keys", \
  ENV{ID_INPUT}="1", ENV{ID_INPUT_KEY}="1", ENV{ID_INPUT_KEYBOARD}="1"
EOM
udevadm control --reload-rules 2>/dev/null || true
udevadm trigger --action=add --subsystem-match=input 2>/dev/null || true

# xorg fbdev config #######################################################
# overlay 的 10-fbdev.conf 也声明了同一块 /dev/fb0
rm -f /etc/X11/xorg.conf.d/10-fbdev.conf
tee /etc/X11/xorg.conf.d/20-modesetting.conf << 'EOM'
Section "Device"
   Identifier  "Rockchip Graphics"
   Driver      "fbdev"
   Option      "fbdev"          "/dev/fb0"
   Option      "DRI"            "2"
EndSection

Section "ServerFlags"
   Option      "BlankTime"      "0"
   Option      "StandbyTime"    "0"
   Option      "SuspendTime"    "0"
   Option      "OffTime"        "0"
   Option      "DontVTSwitch"   "true"
   Option      "DontZap"         "true"
EndSection

Section "InputDevice"
   Identifier  "Mouse0"
   Driver      "void"
EndSection
EOM

# 光标由 xinit 的 -nocursor 关闭；旧镜像若装过 unclutter，这里卸掉以免抢 DISPLAY、误进客户窗口列表。
systemctl stop unclutter 2>/dev/null || true
systemctl disable unclutter 2>/dev/null || true
systemctl mask unclutter 2>/dev/null || true
DEBIAN_FRONTEND=noninteractive apt-get purge -y unclutter 2>/dev/null || true
rm -f /etc/default/unclutter

# NetworkManager 统一管理 wlan0、p2p0 热点和 USB 网卡。
# wpa_supplicant 用 Debian 原版单元，只开 D-Bus 接口给 NetworkManager，不再单独绑 wlan0。
systemctl unmask NetworkManager.service 2>/dev/null || true
rm -f /etc/systemd/system/NetworkManager.service
systemctl enable NetworkManager.service
systemctl enable wpa_supplicant.service

# br0/usb0/usb1 是 ether.service 建的 USB 网卡网桥，地址由 isc-dhcp-server 分配。
# p2p0 只给热点用，否则 nmcli dev wifi connect 不写 ifname 时可能落到 p2p0 上。
# 扫描时不随机 MAC，wlan0 的地址由驱动按 /data/wifimac.txt 设置。
mkdir -p /etc/NetworkManager/conf.d
tee /etc/NetworkManager/conf.d/10-unihiker.conf << 'EOM'
[main]
plugins=keyfile

[keyfile]
unmanaged-devices=interface-name:br0;interface-name:usb0;interface-name:usb1

[device]
wifi.scan-rand-mac-address=no

[device-p2p0]
match-device=interface-name:p2p0
allowed-connections=id:Hotspot
EOM

mkdir -p /etc/NetworkManager/system-connections
chmod 700 /etc/NetworkManager/system-connections

# 手改 system-connections 里的文件后自动生效，用法和以前改 wpa_supplicant.conf 一样。
# NetworkManager 只认 root 所有、权限 600 的文件，这里顺手改好。
tee /usr/local/sbin/unihiker-nm-reload << 'EOM'
#!/bin/sh
dir=/etc/NetworkManager/system-connections
find "$dir" -maxdepth 1 -type f -name '*.nmconnection' \
  \( ! -user root -o ! -group root -o -perm /077 \) \
  -exec chown root:root {} + -exec chmod 600 {} +
nmcli connection reload || true
EOM
chmod 755 /usr/local/sbin/unihiker-nm-reload

tee /etc/systemd/system/unihiker-nm-reload.service << 'EOM'
[Unit]
Description=Reload NetworkManager connection files
After=NetworkManager.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/unihiker-nm-reload
EOM

tee /etc/systemd/system/unihiker-nm-reload.path << 'EOM'
[Unit]
Description=Watch NetworkManager connection files
After=NetworkManager.service

[Path]
PathChanged=/etc/NetworkManager/system-connections

[Install]
WantedBy=multi-user.target
EOM
systemctl enable unihiker-nm-reload.path

# 有人按树莓派的习惯放一份 wpa_supplicant.conf 时，开机在 NetworkManager 启动前转成连接文件。
tee /etc/systemd/system/unihiker-m10-network-migrate.service << 'EOM'
[Unit]
Description=Import Wi-Fi networks from wpa_supplicant.conf into NetworkManager
Before=NetworkManager.service
ConditionPathExists=/etc/wpa_supplicant/wpa_supplicant.conf

[Service]
Type=oneshot
ExecStart=/usr/bin/python3.11 -m unihiker_m10_network.migrate

[Install]
WantedBy=multi-user.target
EOM
systemctl enable unihiker-m10-network-migrate.service
# 兼容旧版服务名
systemctl disable unihiker-wifi-migrate.service 2>/dev/null || true
rm -f /etc/systemd/system/unihiker-wifi-migrate.service

# PyboardWeb.service
# 注意：pyboardWeb 使用 python3.11（系统默认 Python）
tee /etc/systemd/system/PyboardWeb.service <<- 'EOM'
[Unit]
Description=PyboardWeb Service (python3.11)
StartLimitIntervalSec=500

[Service]
Type=simple
User=root
Group=root
Restart=always
RestartSec=1s
# 明确指定 PATH，确保使用系统 Python 3.11，不使用虚拟环境
Environment="PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
ExecStart=/bin/bash -c 'cd /opt/unihiker/pyboardWeb && /usr/bin/python3.11 startServer.py'

[Install]
WantedBy=default.target
EOM

# 编译 pyboardWeb 扩展（使用 python3.11）
# 预编译缓存：/media/resource/prebuilt/pyboardWeb/{cn,en}/
# 强制重编：FORCE_PYBOARDWEB_BUILD=1 ./build.sh rootfs-upgrade
_build_or_use_pyboardweb() {
  local lang="$1"   # cn | en
  local dir="/opt/unihiker/pyboardWeb/pyboardWeb_${lang}"
  local prebuilt="/media/resource/prebuilt/pyboardWeb/${lang}"
  local so_name
  so_name="$(python3.11 -c "import sysconfig; print('app' + sysconfig.get_config_var('EXT_SUFFIX'))")"
  mkdir -p "$prebuilt"
  pushd "$dir" >/dev/null

  # 用内容 md5，不用 mtime：每次 cp 到 /opt 都会刷新 app.py 时间，-nt 会误判为需要重编
  local src_md5="" stamp="$prebuilt/app.py.md5"
  if [ -f app.py ]; then
    src_md5="$(md5sum app.py | awk '{print $1}')"
  fi
  local use_prebuilt=0
  if [ "${FORCE_PYBOARDWEB_BUILD:-0}" != "1" ] && [ -f "$prebuilt/$so_name" ]; then
    if [ -z "$src_md5" ] || { [ -f "$stamp" ] && [ "$(cat "$stamp")" = "$src_md5" ]; }; then
      use_prebuilt=1
    else
      echo "app.py changed; rebuilding pyboardWeb_${lang}"
    fi
  fi

  if [ "$use_prebuilt" = "1" ]; then
    echo "Using prebuilt pyboardWeb_${lang}: $prebuilt/$so_name"
    cp -f "$prebuilt/$so_name" "./$so_name"
    rm -f app.py app.c
    # build/ 里是前端页面，只删 Cython 的中间目录
    rm -rf build/temp.* build/lib.*
    echo "✓ Skipped Cython build for pyboardWeb_${lang}"
  else
    echo "Building pyboardWeb_${lang} extension (Cython / app)..."
    local jobs
    jobs="$(nproc 2>/dev/null || echo 1)"
    if python3.11 setup.py build_ext --inplace --parallel "$jobs"; then
      echo "✓ pyboardWeb_${lang} extension built successfully"
      if [ -f "./$so_name" ]; then
        cp -f "./$so_name" "$prebuilt/$so_name"
        [ -n "$src_md5" ] && echo "$src_md5" > "$stamp"
        echo "Cached prebuilt to $prebuilt/$so_name"
      fi
      rm -f app.c app.py
      rm -rf build/temp.* build/lib.*
    else
      echo "✗ Warning: pyboardWeb_${lang} extension build failed; continuing with app.py (pure Python)"
    fi
  fi
  popd >/dev/null
}

_build_or_use_pyboardweb cn
_build_or_use_pyboardweb en

# 注意：startServer.py 已在 resource 目录中修改为使用 python3.11
# 当文件被复制到 /opt/unihiker/pyboardWeb/ 时，将自动使用 python3.11

systemctl disable PyboardWeb
systemctl enable PyboardWeb

# Jupyter.service
tee /etc/systemd/system/Jupyter.service <<- 'EOM'
[Unit]
Description=A description for your custom service goes here
StartLimitIntervalSec=500

[Service]
Type=simple
Restart=always
RestartSec=1s
# 服务端是系统 Python 3.11 的 Notebook 6；内核和 !pip、终端走 pyenv 的 Python 3.12
Environment=PYENV_ROOT=/root/.pyenv
Environment=PATH=/root/.pyenv/shims:/root/.pyenv/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
# 教学板约定：空 token，点击服务即可进入；仅在可信网络使用。
ExecStart=/bin/bash -c 'cd /root && export SHELL=/bin/bash && /usr/local/bin/jupyter notebook --ip=* --port=8888 --NotebookApp.notebook_dir=/root --no-browser --allow-root --NotebookApp.token= --NotebookApp.disable_check_xsrf=True --NotebookApp.show_banner=False'

[Install]
WantedBy=default.target
EOM

systemctl start Jupyter
systemctl stop Jupyter

# SIoT.service
tee /etc/systemd/system/SIoT.service <<- 'EOM'
[Unit]
Description=A description for your custom service goes here
StartLimitIntervalSec=500
[Service]
Type=simple
User=root
Group=root
Restart=always
RestartSec=1s
ExecStart=/opt/unihiker/SIoT/SIoT_unihiker
[Install]
EOM

systemctl start SIoT
systemctl stop SIoT

# FileShare.service
tee /etc/systemd/system/FileShare.service <<- 'EOM'
[Unit]
Description=A description for your custom service goes here

[Service]
ExecStart=/bin/bash -c "systemctl start smbd nmbd; echo successfully started; sleep infinity"
ExecStop=/bin/bash -c "systemctl stop smbd nmbd"

[Install]
EOM

systemctl start FileShare
systemctl stop FileShare

# ScreenShare.service
tee /etc/systemd/system/ScreenShare.service <<- 'EOM'
[Unit]
Description=ScreenShare (x0vncserver) for PyboardUI
StartLimitIntervalSec=500
StartLimitBurst=10
After=PyboardUI.service
Wants=PyboardUI.service

[Service]
Type=forking
User=root
Environment=DISPLAY=:0
ExecStartPre=/bin/bash -c 'for i in {1..200}; do [ -S /tmp/.X11-unix/X0 ] && exit 0; sleep 0.1; done; echo "ERROR: X display :0 not ready (/tmp/.X11-unix/X0 missing)" >&2; exit 1'
# Debian 的 x0vncserver 包装脚本不指定 localhost 时只监听 127.0.0.1，VNC 客户端和 Mind+ 连不进来
ExecStart=/bin/bash -c 'x0vncserver -localhost no -SecurityTypes VncAuth -rfbauth /root/.vnc/passwd'
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target

EOM

systemctl start ScreenShare
systemctl stop ScreenShare

# Mind+V2的远程桌面服务，代理开机启动，但 5900 仍仅由 Home 的屏幕分享开关控制。
tee /etc/systemd/system/vnc-websockify.service >/dev/null <<'EOM'
[Unit]
Description=VNC WebSocket proxy
After=network.target

[Service]
Type=simple
ExecStart=/usr/bin/websockify 0.0.0.0:6080 127.0.0.1:5900
Restart=on-failure
RestartSec=3s

[Install]
WantedBy=multi-user.target
EOM
systemctl enable vnc-websockify.service || exit 1

# PyboardUI.service
# 使用 xinit 启动 X 服务器和 PyboardUI
# 注意：pyboardUI 使用 python3.11（系统默认 Python）
tee /etc/systemd/system/PyboardUI.service <<- 'EOM'
[Unit]
Description=PyboardUI GUI Application
After=network.target firstRun.service
Wants=firstRun.service

[Service]
Type=simple
User=root
Group=root
Environment=DISPLAY=:0
Environment=XAUTHORITY=/root/.Xauthority
Environment=TSLIB_CALIBFILE=/etc/pointercal

# 清理旧的 X 资源，避免启动冲突
ExecStartPre=/usr/bin/bash -c 'rm -f /tmp/.X0-lock /tmp/.X11-unix/X0'

# 使用 xinit 启动 X 服务器；先起无边框的 xfwm4，再跑 PyboardUI。
# OpenCV/示例的全屏窗口依赖窗口管理器，否则会出现偏位、灰边、带标题栏。
ExecStart=/usr/bin/xinit /bin/bash -c 'xfwm4 --replace --compositor=off >/tmp/xfwm4.log 2>&1 & sleep 0.5; cd /opt/unihiker/pyboardUI && /usr/bin/python3.11 -c "import pyboardgui"' -- :0 -s 0 -dpms -dpi 100 -nocursor -nolisten tcp

Restart=always
RestartSec=3s
StartLimitIntervalSec=30
StartLimitBurst=3

[Install]
WantedBy=multi-user.target
EOM
echo "✓ PyboardUI service configured (xinit)"

# 启用 PyboardUI 服务
echo "Enabling PyboardUI service..."
systemctl enable PyboardUI.service
echo "✓ PyboardUI.service enabled"
echo "Note: xinit will start the X server and run PyboardUI"

# 禁用 tty1 的 getty，避免与 Xorg/xinit 抢占控制台导致 SIGHUP（表现为 xinit unexpected signal 1）
systemctl disable getty@tty1.service 2>/dev/null || true
systemctl mask getty@tty1.service 2>/dev/null || true

# 禁用 lightdm（显示管理器会尝试启动 X 并抢占 :0 / VT）
systemctl disable lightdm.service 2>/dev/null || true
systemctl stop lightdm.service 2>/dev/null || true
systemctl mask lightdm.service 2>/dev/null || true


# 编译 pyboardUI 扩展（使用 python3.11）
# 预编译缓存：/media/resource/prebuilt/pyboardUI/
# 按 pyboardgui.py 的 md5 判断，不用 mtime（cp 会刷新时间导致每次都重编）
# 强制重编：FORCE_PYBOARDUI_BUILD=1 ./build.sh rootfs-upgrade
pushd /opt/unihiker/pyboardUI
PYBOARDUI_PREBUILT="/media/resource/prebuilt/pyboardUI"
PYBOARDUI_SO="$(python3.11 -c "import sysconfig; print('pyboardgui' + sysconfig.get_config_var('EXT_SUFFIX'))")"
PYBOARDUI_STAMP="$PYBOARDUI_PREBUILT/pyboardgui.py.md5"
mkdir -p "$PYBOARDUI_PREBUILT"

PYBOARDUI_MD5=""
if [ -f pyboardgui.py ]; then
  PYBOARDUI_MD5="$(md5sum pyboardgui.py | awk '{print $1}')"
fi

_use_prebuilt=0
if [ "${FORCE_PYBOARDUI_BUILD:-0}" != "1" ] && [ -f "$PYBOARDUI_PREBUILT/$PYBOARDUI_SO" ]; then
  if [ -z "$PYBOARDUI_MD5" ] || { [ -f "$PYBOARDUI_STAMP" ] && [ "$(cat "$PYBOARDUI_STAMP")" = "$PYBOARDUI_MD5" ]; }; then
    _use_prebuilt=1
  else
    echo "pyboardgui.py changed; rebuilding"
  fi
fi

if [ "$_use_prebuilt" = "1" ]; then
  echo "Using prebuilt pyboardUI: $PYBOARDUI_PREBUILT/$PYBOARDUI_SO"
  cp -f "$PYBOARDUI_PREBUILT/$PYBOARDUI_SO" "./$PYBOARDUI_SO"
  rm -f pyboardgui.py pyboardgui.c
  rm -rf build
  echo "✓ Skipped Cython build"
else
  echo "Building pyboardUI extension (Cython / pyboardgui)..."
  JOBS="$(nproc 2>/dev/null || echo 1)"
  if python3.11 setup.py build_ext --inplace --parallel "$JOBS"; then
    echo "✓ pyboardUI extension built successfully"
    if [ -f "./$PYBOARDUI_SO" ]; then
      cp -f "./$PYBOARDUI_SO" "$PYBOARDUI_PREBUILT/$PYBOARDUI_SO"
      [ -n "$PYBOARDUI_MD5" ] && echo "$PYBOARDUI_MD5" > "$PYBOARDUI_STAMP"
      echo "Cached prebuilt to $PYBOARDUI_PREBUILT/$PYBOARDUI_SO"
    fi
    rm -f pyboardgui.py
    rm -f pyboardgui.c
    rm -rf build
  else
    echo "✗ Warning: pyboardUI extension build failed; continuing with pyboardgui.py (pure Python)"
  fi
fi
popd

#usb-mount@.service
tee /etc/systemd/system/usb-mount@.service <<- 'EOM'
[Unit]
Description=Mount USB Drive on %i

[Service]
Type=oneshot
RemainAfterExit=true
ExecStart=/etc/systemd/system/usb-mount.sh add %i
ExecStop=/etc/systemd/system/usb-mount.sh remove %i
EOM

tee /etc/systemd/system/usb-mount.sh <<- 'EOM'
#!/bin/bash
# 可移动介质自动挂载。启动盘（eMMC/TF/U 盘）上的系统分区必须跳过，
# 否则从 TF/U 盘启动时会把 boot/rootfs/overlay 再挂到 /media/*。

ACTION=$1
DEVBASE=$2
DEVICE="/dev/${DEVBASE}"
MNT_PATH="/media/${DEVBASE}"

log() { logger -t usb-mount "$*"; echo "[usb-mount] $*"; }

disk_of_part() {
  local p="$1"
  case "$p" in
    /dev/mmcblk*p[0-9]*|/dev/nvme*p[0-9]*|/dev/loop*p[0-9]*)
      echo "$p" | sed -E 's/p[0-9]+$//'
      ;;
    /dev/sd[a-z]*[0-9]*|/dev/vd[a-z]*[0-9]*|/dev/xvd[a-z]*[0-9]*)
      echo "$p" | sed -E 's/[0-9]+$//'
      ;;
    *) return 1 ;;
  esac
}

resolve_boot_disk() {
  local src disk cdev
  for src in \
    "$(findmnt -n -o SOURCE / 2>/dev/null || true)" \
    "$(findmnt -n -o SOURCE /boot 2>/dev/null || true)"
  do
    case "$src" in overlay|none|"") continue ;; esac
    disk=$(disk_of_part "$src" 2>/dev/null) || continue
    [ -b "$disk" ] && { echo "$disk"; return 0; }
  done
  src=$(sed -n 's/.*root=\([^ ]*\).*/\1/p' /proc/cmdline 2>/dev/null || true)
  case "$src" in
    /dev/*)
      disk=$(disk_of_part "$src" 2>/dev/null) || true
      [ -n "$disk" ] && [ -b "$disk" ] && { echo "$disk"; return 0; }
      ;;
  esac
  for c in /dev/disk/by-partlabel/rootfs /dev/disk/by-partlabel/ROOTFS; do
    [ -e "$c" ] || continue
    cdev=$(readlink -f "$c")
    findmnt -n "$cdev" >/dev/null 2>&1 || continue
    disk=$(disk_of_part "$cdev" 2>/dev/null) || continue
    [ -b "$disk" ] && { echo "$disk"; return 0; }
  done
  return 1
}

# 固件 GPT 系统分区名（parameter）；数据盘无这些 label 仍可挂
is_system_partlabel() {
  case "$1" in
    uboot|trust|misc|recovery|swap|boot|rootfs|overlay| \
    UBOOT|TRUST|MISC|RECOVERY|SWAP|BOOT|ROOTFS|OVERLAY)
      return 0 ;;
  esac
  return 1
}

should_skip_mount() {
  local fstype plabel my_disk boot_disk

  # 已挂载（含 /boot、/、/media 下系统用法）
  if findmnt -n "$DEVICE" >/dev/null 2>&1; then
    log "skip already-mounted ${DEVICE}"
    return 0
  fi

  fstype="$(/sbin/blkid -o value -s TYPE "$DEVICE" 2>/dev/null || true)"
  case "$fstype" in
    swap|crypto_LUKS)
      log "skip fstype=${fstype} ${DEVICE}"
      return 0
      ;;
  esac

  plabel="$(lsblk -no PARTLABEL "$DEVICE" 2>/dev/null | head -n1 | tr -d '[:space:]')"
  if is_system_partlabel "$plabel"; then
    log "skip system PARTLABEL=${plabel} ${DEVICE}"
    return 0
  fi

  my_disk=$(disk_of_part "$DEVICE" 2>/dev/null || true)
  boot_disk=$(resolve_boot_disk 2>/dev/null || true)
  if [ -n "$my_disk" ] && [ -n "$boot_disk" ] && [ "$my_disk" = "$boot_disk" ]; then
    log "skip boot-disk partition ${DEVICE} (disk=${boot_disk})"
    return 0
  fi

  # eMMC 整盘不作为「热插拔数据盘」自动挂（仅 mmcblk0）
  case "$my_disk" in
    /dev/mmcblk0)
      log "skip eMMC ${DEVICE}"
      return 0
      ;;
  esac

  return 1
}

do_mount()
{
    if should_skip_mount; then
      return 0
    fi

    mkdir -p "$MNT_PATH"
    FSTYPE="$(/sbin/blkid -o value -s TYPE "$DEVICE" 2>/dev/null || true)"
    if [[ -n "$FSTYPE" ]]; then
        log "mount add dev=${DEVICE} fstype=${FSTYPE} mnt=${MNT_PATH}"
        case "$FSTYPE" in
            vfat|fat)
                mount -t vfat "$DEVICE" "$MNT_PATH"
                ;;
            *)
                mount -t auto "$DEVICE" "$MNT_PATH"
                ;;
        esac
    else
        log "mount add dev=${DEVICE} fstype=unknown mnt=${MNT_PATH}"
        mount -t auto "$DEVICE" "$MNT_PATH"
    fi

    if [[ $? -ne 0 ]]; then
        log "mount failed dev=${DEVICE} mnt=${MNT_PATH}"
        rmdir "$MNT_PATH" 2>/dev/null || true
    fi
}

do_unmount()
{
    # 勿卸系统挂载点：只卸我们在 /media/<dev> 下建的
    if [[ -e "$MNT_PATH" ]] && findmnt -n --mountpoint "$MNT_PATH" >/dev/null 2>&1; then
        log "umount remove dev=${DEVICE} mnt=${MNT_PATH}"
        umount "$MNT_PATH" 2>/dev/null || true
        rmdir "$MNT_PATH" 2>/dev/null || true
    fi
}
case "${ACTION}" in
    add)
        do_mount
        ;;
    remove)
        do_unmount
        ;;
esac
EOM

chmod 0755 /etc/systemd/system/usb-mount.sh

tee /etc/udev/rules.d/99-usb-sd.rules <<- 'EOM'
# 可移动介质：只触发分区；是否真挂由 usb-mount.sh 判断（跳过启动盘/系统 GPT 分区）。
# USB 任意 sdX 分区；TF 槽常见为 mmcblk1（eMMC=mmcblk0，脚本内也会拒挂 eMMC）。
KERNEL=="sd[a-z][0-9]*", SUBSYSTEM=="block", ENV{DEVTYPE}=="partition", ACTION=="add", RUN+="/usr/bin/systemctl start usb-mount@%k.service"
KERNEL=="sd[a-z][0-9]*", SUBSYSTEM=="block", ENV{DEVTYPE}=="partition", ACTION=="remove", RUN+="/usr/bin/systemctl stop usb-mount@%k.service"
KERNEL=="mmcblk1p[0-9]*", SUBSYSTEM=="block", ENV{DEVTYPE}=="partition", ACTION=="add", RUN+="/usr/bin/systemctl start usb-mount@%k.service"
KERNEL=="mmcblk1p[0-9]*", SUBSYSTEM=="block", ENV{DEVTYPE}=="partition", ACTION=="remove", RUN+="/usr/bin/systemctl stop usb-mount@%k.service"
EOM

# 让当前系统立刻生效（做镜像时也无害）
systemctl daemon-reload || true
udevadm control --reload-rules || true
udevadm trigger || true


# samba & vncpasswd（包未装上时跳过，避免连锁报错）
systemctl disable smbd 2>/dev/null || true
systemctl disable nmbd 2>/dev/null || true

update-alternatives --install /usr/bin/python python /usr/bin/python3.11 10

if command -v smbpasswd >/dev/null 2>&1; then
  mkdir -p /etc/samba
  touch /etc/samba/smb.conf
  grep -qxF "[root]" /etc/samba/smb.conf || tee -a /etc/samba/smb.conf <<- 'EOM'
[root]
    comment = root
    path = /root
    browseable = yes
    read only = no
    guest ok = no
    valid users = root
EOM

  grep -qxF "[media]" /etc/samba/smb.conf || tee -a /etc/samba/smb.conf <<- 'EOM'
[media]
    comment = media
    path = /media
    browseable = yes
    read only = no
    guest ok = no
    valid users = root
EOM

  (echo "dfrobot"; echo "dfrobot") | smbpasswd -s -a root || echo "Warning: smbpasswd failed"
else
  echo "Warning: samba not installed; skip smb.conf/smbpasswd"
fi

if command -v vncpasswd >/dev/null 2>&1; then
  mkdir -p /root/.vnc/
  echo dfrobot | vncpasswd -f > /root/.vnc/passwd
  chown -R root:root /root/.vnc
  chmod 0600 /root/.vnc/passwd
else
  echo "Warning: vncpasswd not installed; skip VNC password"
fi

# xrdp & pulseaudio & ffmpeg & espeak
if [ -f /etc/xrdp/xrdp.ini ]; then
line=$(awk '/; Session types/{print NR; exit}' /etc/xrdp/xrdp.ini)
if [ -n "$line" ]; then
  sed -i "${line},\$d" /etc/xrdp/xrdp.ini
else
  echo "Warning: /etc/xrdp/xrdp.ini marker not found; skip truncation"
fi

grep -qxF "[vnc-any]" /etc/xrdp/xrdp.ini || tee -a /etc/xrdp/xrdp.ini <<- 'EOM'
[vnc-any]
name=vnc-any
lib=libvnc.so
ip=127.0.0.1
port=5900
username=na
password=dfrobot
EOM
replace_line 'security_layer=negotiate' 'security_layer=rdp' /etc/xrdp/xrdp.ini
replace_line 'crypt_level=high' 'crypt_level=none' /etc/xrdp/xrdp.ini
replace_line 'ssl_protocols=TLSv1.2, TLSv1.3' 'ssl_protocols= SSLv3, TLSv1, TLSv1.1, TLSv1.2, TLSv1.3' /etc/xrdp/xrdp.ini
else
  echo "Warning: xrdp not installed; skip xrdp.ini patch"
fi

# pydub 将在 python3.12 虚拟环境中安装（见后续虚拟环境安装部分）

replace_line 'ConditionUser=!root' '#ConditionUser=!root' /usr/lib/systemd/user/pulseaudio.service
replace_line 'ConditionUser=!root' '#ConditionUser=!root' /usr/lib/systemd/user/pulseaudio.socket

#replace_line 'load-module module-switch-on-port-available' 'load-module module-switch-on-connect' /etc/pulse/default.pa
add_line_if_not_exist 'set-card-profile alsa_card.platform-snd_aloop.0 off' /etc/pulse/default.pa

systemctl --user enable pulseaudio
apt_install ffmpeg libavcodec-extra
apt_install memtester
apt_install espeak libespeak1 espeak-data

if [ -d /usr/lib/aarch64-linux-gnu/espeak-data ] && [ -d /media/resource/espeak ]; then
  cp -r /media/resource/espeak/* /usr/lib/aarch64-linux-gnu/espeak-data/ || true
  pushd /usr/lib/aarch64-linux-gnu/espeak-data/ >/dev/null || true
  command -v espeak >/dev/null 2>&1 && espeak --compile=zh || echo "Warning: espeak --compile=zh skipped"
  popd >/dev/null || true
  if [ -f /usr/lib/aarch64-linux-gnu/espeak-data/voices/default ]; then
    replace_line 'language en' 'language zh' /usr/lib/aarch64-linux-gnu/espeak-data/voices/default
  fi
else
  echo "Warning: espeak data dir missing; skip zh voice patch"
fi

# pulseaudiofirstrun.service
tee /opt/unihiker/pulseaudiofirstrun.sh << 'EOM'
#!/bin/bash
while ! pactl stat > /dev/null 2>&1; do sleep 0.5; done;
sleep 0.5
pactl set-default-source alsa_input.platform-acodec-sound.stereo-fallback
systemctl --user disable pulseaudiofirstrun
EOM


tee /usr/lib/systemd/user/pulseaudiofirstrun.service <<- 'EOM'
[Unit]
Description=pulse audio first run

[Service]
Type=simple
User=root
Group=root
ExecStart=/bin/bash /opt/unihiker/pulseaudiofirstrun.sh

[Install]
WantedBy=default.target
EOM

systemctl --user disable pulseaudiofirstrun
systemctl --user enable pulseaudiofirstrun

# update pyenv & python versions & unihiker package
#
# (removed tiny guard)
#
#安装pyenv
sleep 3
# Python 3.12.7 用预编译包，不在板上编译，只需要它运行时链接的库和 pip 编源码包用的工具。
# 都从 bookworm 源装；旧的 Debian 10 离线仓库会和系统库冲突，已不再使用。
apt_install build-essential make pkg-config ca-certificates curl openssl \
  libssl-dev libffi-dev zlib1g-dev libbz2-dev liblzma-dev \
  libsqlite3-dev libreadline-dev libncurses-dev uuid-dev tk-dev
tar xzf "/media/packages/pyenv-offline.tar.gz" -C /root/ --same-owner  --warning=no-timestamp
# 验证pyenv安装完整性
PYENV_VERSIONS="/root/.pyenv/versions"
echo "Verifying pyenv installation..."
if [ -d "$PYENV_VERSIONS" ]; then
    echo "pyenv directory layout OK"
else
    echo "Fatal: incomplete pyenv install, missing versions dir" >&2
    exit 1
fi
echo 'export PYENV_ROOT="$HOME/.pyenv"' >> ~/.bashrc
echo 'export PATH="$PYENV_ROOT/bin:$PATH"' >> ~/.bashrc
echo 'export LD_LIBRARY_PATH="$PYENV_ROOT/versions/3.12.7/lib:${LD_LIBRARY_PATH:-}"' >> ~/.bashrc
echo 'eval "$(pyenv init -)"' >> ~/.bashrc
sleep 2
cat ~/.bashrc
source ~/.bashrc
sleep 3
# 最终验证
echo "Running final verification..."
if command -v pyenv &>/dev/null; then
    echo "pyenv version:$(pyenv --version | cut -d' ' -f2)"
    echo "√√√ Environment deploy OK √√√"
else
    echo "Error: pyenv not installed correctly" >&2
    exit 1
fi
echo "pyenv install complete"
sleep 3
pyenv versions
echo "Extracting Python version files (prebuilt with SSL support)..."
check_md5 "/media/packages/python-3.12.unihiker.tar.gz" "f18af7b188e8292297f32b5d593fab34"
tar xzf /media/packages/python-3.12.unihiker.tar.gz -C /root/.pyenv/versions --warning=no-timestamp
#CONFIGURE_OPTS="--with-ssl" PYTHON_CONFIGURE_OPTS="--enable-optimizations" pyenv install 3.12.7
# 刷新 pyenv 的 Python 列表
pyenv rehash  
echo "Python versions seen by pyenv:"
pyenv versions
# 使用 pyenv 的 python3.12.7 作为用户默认 Python 版本
echo "Setting pyenv python3.12.7 as user default Python..."
pyenv global 3.12.7
sleep 2

# 确保 pyenv 的 python3.12 在 PATH 中
export PATH="$PYENV_ROOT/versions/3.12.7/bin:$PATH"
# 确保能找到 libpython3.12.so.1.0（预编译包未设置 rpath）
if [ -d "$PYENV_ROOT/versions/3.12.7/lib" ]; then
  export LD_LIBRARY_PATH="$PYENV_ROOT/versions/3.12.7/lib:${LD_LIBRARY_PATH:-}"
fi

# 检查 python3.12 是否有 SSL 支持
echo "Checking python3.12 SSL support..."
PYTHON312_PATH=$(which python3.12)
if [ -z "$PYTHON312_PATH" ]; then
  PYTHON312_PATH="$PYENV_ROOT/versions/3.12.7/bin/python3.12"
fi
echo "Using Python 3.12 path: $PYTHON312_PATH"
# 为 python 和 pip 创建软链接，确保 pyenv 可以通过 global 控制 python/pip
echo "Creating python/pip symlinks for pyenv python3.12.7..."
PYENV_BIN_DIR="$PYENV_ROOT/versions/3.12.7/bin"

$PYTHON312_PATH -c "import ssl" 2>/dev/null
if [ $? -ne 0 ]; then
  echo "Warning: pyenv python3.12 lacks SSL support"
  echo "Will use --trusted-host when installing packages to bypass SSL verify"
else
  echo "python3.12 SSL support OK"
fi

# 设置 LD_LIBRARY_PATH，确保能找到 Python 的共享库
PYTHON312_LIB_DIR="$PYENV_ROOT/versions/3.12.7/lib"
if [ -d "$PYTHON312_LIB_DIR" ]; then
  export LD_LIBRARY_PATH="$PYTHON312_LIB_DIR:$LD_LIBRARY_PATH"
  echo "LD_LIBRARY_PATH: $LD_LIBRARY_PATH"
  echo "Checking Python shared lib: $PYTHON312_LIB_DIR/libpython3.12.so.1.0"
  if [ -f "$PYTHON312_LIB_DIR/libpython3.12.so.1.0" ]; then
    echo "✓ Python shared library exists: $PYTHON312_LIB_DIR/libpython3.12.so.1.0"
  else
    echo "✗ Warning: Python shared library missing: $PYTHON312_LIB_DIR/libpython3.12.so.1.0"
    echo "Trying other library locations..."
    find "$PYENV_ROOT/versions/3.12.7" -name "libpython3.12.so*" 2>/dev/null | head -5
  fi
else
  echo "✗ Warning: Python lib directory missing: $PYTHON312_LIB_DIR"
fi

# 在 pyenv 的 python3.12.7 中安装所有用户库（不再使用虚拟环境）
echo "Installing libraries into pyenv python3.12.7..."

# dbus-python / PyGObject 需要的系统编译依赖放在脚本末尾一起装。
# 所有库安装到 pyenv 的 python3.12.7 全局 site-packages
# 离线池：PIP312_OFFLINE（./scripts/packages/fetch.sh）；默认禁止在线兜底
# 不要用 ls *.whl：set -x 会把目录里每个文件名都打出来
_pip312_has_wheels() {
  [ -d "$PIP312_OFFLINE" ] || return 1
  find "$PIP312_OFFLINE" -maxdepth 1 -name '*.whl' -print -quit | grep -q .
}
pip312() {
  local pkg="$1"
  local name="${pkg%%[<>=!]*}"
  _pip312_ok() {
    "$PYTHON312_PATH" -m pip show "$name" >/dev/null 2>&1
  }
  if _pip312_has_wheels; then
    if "$PYTHON312_PATH" -m pip install --no-index --find-links "$PIP312_OFFLINE" "$pkg" \
      || _pip312_ok; then
      return 0
    fi
    echo "Offline miss for $pkg; trying online..."
    if [ "$ALLOW_ONLINE" != "1" ]; then
      echo "Error: pip312 offline install failed: $pkg (RK_OFFLINE=1)" >&2
      exit 1
    fi
  elif [ "$ALLOW_ONLINE" != "1" ]; then
    echo "Error: pip312-offline empty; cannot install $pkg (RK_OFFLINE=1)" >&2
    exit 1
  fi
  if "$PYTHON312_PATH" -m pip install "$pkg" || _pip312_ok; then
    return 0
  fi
  echo "Warning: pip312 install failed: $pkg"
}

# 若离线目录已有较全轮子，可一次性装完（更快）；失败再逐个兜底
# dbus-python / pycairo / PyGObject 需要系统 -dev，不放进这一批
if [ -f "$PIP312_OFFLINE/requirements.txt" ] && _pip312_has_wheels; then
  echo "Batch offline install: $PIP312_OFFLINE"
  REQ_EARLY="$(mktemp)"
  grep -vE '^[[:space:]]*(dbus-python|pycairo|PyGObject)([=<>!].*)?[[:space:]]*$' \
    "$PIP312_OFFLINE/requirements.txt" > "$REQ_EARLY"
  "$PYTHON312_PATH" -m pip install --no-index --find-links "$PIP312_OFFLINE" \
    -r "$REQ_EARLY" \
    || echo "Warning: batch offline install had failures; per-package fallback below"
  rm -f "$REQ_EARLY"
fi

pip312 requests
pip312 opencv-python
pip312 scikit-learn
pip312 pygame
pip312 tensorflow
pip312 pyaudio
pip312 PyBluez-updated
pip312 pyttsx3
pip312 sympy
pip312 pyphysicssandbox
pip312 vpython
pip312 pgzero
pip312 beautifulsoup4
pip312 xlrd
pip312 xlsxwriter
pip312 pandas
pip312 jieba
pip312 wordcloud
pip312 qrcode
pip312 myqr
pip312 pyecharts
pip312 imageio
pip312 pillow
pip312 scikit-image
pip312 pynput
pip312 easygui
pip312 bluepy
pip312 schedule
pip312 pyautogui
pip312 scrapy
pip312 pymysql
pip312 django
pip312 imutils
pip312 statsmodels
pip312 matplotlib
pip312 seaborn
# opencv-utils 已移除（Python 3.12 不兼容）
pip312 df-xfyun-speech
pip312 pywebio
pip312 baidu-aip
pip312 opencv-contrib-python
# OpenCV 5.0 wheel 的 cv2/data 是空的（上游未打进 Haar XML），示例用 cv2.data.haarcascades 会找不到模型。
# 从 resource/opencv-data/ 补进 site-packages/cv2/data/（装完 opencv 之后再拷，避免被覆盖）。
OCV_DATA="$("$PYTHON312_PATH" -c 'import cv2, os; print(os.path.join(os.path.dirname(cv2.__file__), "data"))' 2>/dev/null || true)"
if [ -n "$OCV_DATA" ] && [ -d "$OCV_DATA" ] && [ -d /media/resource/opencv-data ]; then
  cp -f /media/resource/opencv-data/*.xml "$OCV_DATA/"
  echo "Patched OpenCV Haar cascade XML -> $OCV_DATA"
else
  echo "Warning: could not patch OpenCV Haar cascade XML (OCV_DATA=$OCV_DATA)"
fi
pip312 pyzbar
pip312 dominate
pip312 pypinyin
pip312 onnxruntime
pip312 webssh
pip312 xlwt
pip312 pydub
pip312 ipykernel
pip312 nmcli
pip312 netifaces2
# mind+模型训练在M10上推理的库
pip312 model-mp-core
pip312 model-mp-io
pip312 PyYAML
# Jupyter 服务跑在系统 Python 3.11 上，默认的 python3 内核换成这里的 3.12，用户库都在 3.12 里。
# 覆盖 3.11 的 ipykernel 装到 /usr/local/share/jupyter/kernels/python3 的那份。
"$PYTHON312_PATH" -m ipykernel install --prefix /usr/local --name python3 --display-name "Python 3" \
  || echo "Warning: failed to register Python 3.12 Jupyter kernel"
# dbus-python / pycairo / PyGObject 延后到脚本末尾：先装系统 -dev，再离线优先

echo "pyenv python3.12.7 global libs install complete"
# 在 pyenv python3.12.7 中安装 unihiker、pinpong、siot
echo "Installing unihiker, pinpong, siot into pyenv python3.12.7..."

# unihiker 0.0.30.1：系统无旗黑时运行时装包内字体；pinpong 仍 0.6.3.2
echo "Updating unihiker (0.0.30.1)"
sleep 3
UNIHIKER_WHL="$PIP312_OFFLINE/unihiker-0.0.30.1-py3-none-any.whl"
UNIHIKER_MD5="caefaa73e71b1327233ee14e9675f239"
require_offline_file "$UNIHIKER_WHL"
file_md5=$(md5sum "$UNIHIKER_WHL" | awk '{ print $1 }')
if [ "$file_md5" != "$UNIHIKER_MD5" ]; then
  echo "Error: md5 mismatch for $UNIHIKER_WHL" >&2
  exit 1
fi
"$PYTHON312_PATH" -m pip install "$UNIHIKER_WHL" || exit 1
echo "unihiker update complete"
sleep 2

# unihiker-m10-network：GUI、Web（python3.11）和用户程序（python3.12）共用的 Wi-Fi/热点库。
# 发行名 unihiker-m10-network，导入名 unihiker_m10_network。
# 纯 Python、无依赖，在 chroot 里用标准库直接打 wheel，不需要 setuptools 和网络。
echo "Installing unihiker-m10-network"
UNIHIKER_NET_DIST=/tmp/unihiker_m10_network_dist
rm -rf "$UNIHIKER_NET_DIST"
python3.11 -B /media/resource/unihiker_m10_network/build_wheel.py --out "$UNIHIKER_NET_DIST" || exit 1
python3.11 -m pip install --break-system-packages --no-index --no-deps --force-reinstall \
  "$UNIHIKER_NET_DIST"/unihiker_m10_network-*.whl || exit 1
"$PYTHON312_PATH" -m pip install --no-index --no-deps --force-reinstall \
  "$UNIHIKER_NET_DIST"/unihiker_m10_network-*.whl || exit 1
# 卸掉旧包名，避免两套并存
python3.11 -m pip uninstall -y --break-system-packages unihiker_wifi 2>/dev/null || true
"$PYTHON312_PATH" -m pip uninstall -y unihiker_wifi 2>/dev/null || true
rm -rf "$UNIHIKER_NET_DIST"

echo "Updating pinpong (0.6.3.2)"
sleep 3
#md5校对
file_md5=$(md5sum "$PIP312_OFFLINE/pinpong-0.6.3.2.tar.gz" | awk '{ print $1 }')
expected_md5="858846719ec7fa70f2b5f92345753592"
if [ "$file_md5" != "$expected_md5" ]; then
    echo "Error: md5 mismatch for pinpong-0.6.3.2.tar.gz" >&2
    exit 1
fi
sleep 1
apt_install libssl-dev openssl libffi-dev
"$PYTHON312_PATH" -m pip install -v "$PIP312_OFFLINE/pinpong-0.6.3.2.tar.gz" || exit 1
echo "pinpong update complete"
sleep 2

cp /root/.pyenv/versions/3.12.7/lib/python3.12/site-packages/pinpong/base/gd32/unihikerSetUp.sh /opt
chmod +x /opt/unihikerSetUp.sh
sed -i '/^[[:space:]]*exit[[:space:]]\+0[[:space:]]*$/i /opt/unihikerSetUp.sh' /etc/rc.local

pip312 siot
echo "siot update complete"
sleep 2
echo $("$PYTHON312_PATH" -m pip list 2>/dev/null | grep -E "unihiker|siot|pinpong")
sleep 2

echo "=========================================="
echo "Python user libs installed into pyenv python3.12.7"
echo "=========================================="

sleep 2
echo "Updating SIoT V2"
sleep 2
rm -rf /opt/unihiker/SIoT/
sleep 2
# SIoT042 = SIoT041 + 原 0.4.2 地图页补丁（已去掉百度/高德 key）
tar -xzpvf /media/packages/SIoT042.tar.gz -C /opt/unihiker/  --warning=no-timestamp
sleep 2
# 归档内含共用示例 TLS 私钥；删掉密钥文件，首次启动由 firstRun 重新生成。
find /opt/unihiker/SIoT -type f \( -name 'key.pem' -o -name '*.key' \) -delete 2>/dev/null || true
printf '%s\n' \
  'SIoT TLS private keys are NOT shipped in the final image.' \
  'firstRun regenerates device-local self-signed certs under ssl/.' \
  > /opt/unihiker/SIoT/TLS_KEYS.md
check_md5 "/opt/unihiker/SIoT/SIoT_v2/SIoT2.0_en/httpsvr/static/static/js/main.4e0abbe8.js" "171682f5292576cafb61f2ac823e5d39"
check_md5 "/opt/unihiker/SIoT/SIoT_v2/SIoT2.0_cn/httpsvr/static/index.html" \
  "a2565968d784c525571f1de4f620c35c"
check_md5 "/opt/unihiker/SIoT/SIoT_v2/SIoT2.0_en/httpsvr/static/index.html" \
  "7ab7f81229cffc614b74c80adcbc93b2"

rm -f /sha256sum.README /sha256sum.txt

rm -rf /opt/unihiker/pyboardUI/run/*
mkdir -p /opt/unihiker/pyboardUI/run/
pushd /opt/unihiker/pyboardUI/run/
ln -s /opt/unihiker/examples/ demo
ln -s /media/ media
ln -s /root/ root
popd


echo unihiker > /etc/hostname
replace_line '127.0.1.1 ubuntu20' '127.0.1.1 unihiker' /etc/hosts


# 对外版本 v0.5.0（Debian12+6.1 新分区；用户态兼容 0.4.2）
rm -rf /opt/unihiker/Version
touch /opt/unihiker/Version
echo v0.5.0 > /opt/unihiker/Version

echo "Cleaning caches"
apt clean
apt autoclean
apt autoremove
pip cache purge
rm -rf /var/log/*
rm -rf /tmp/*
rm -rf /var/tmp/*
touch /var/log/xrdp.log
chown xrdp:xrdp /var/log/xrdp.log
chmod 644 /var/log/xrdp.log
ln -sf /usr/share/zoneinfo/Asia/Shanghai /etc/localtime

# PyGObject：系统 -dev 走 apt 离线池；Python 包走 pip312-offline
echo "Installing PyGObject system dependencies..."
cat /etc/apt/sources.list

if $cacheAll; then
  mkdir /media/unihikerpip/
  cat /media/upgrade.sh | grep "pip3 install"| head -n -1 | sed "s/install/wheel -w \/media\/unihikerpip/"| bash
fi

echo "Installing dbus-python / pycairo / PyGObject..."
apt_install pkg-config meson ninja-build \
  libcairo2-dev libgirepository1.0-dev gobject-introspection gir1.2-glib-2.0 \
  libglib2.0-dev \
  libdbus-1-dev libdbus-glib-1-dev \
  libffi-dev

# PyGObject 构建时会用 pkg-config 查找 gobject-introspection-1.0.pc
if ! pkg-config --exists 'gobject-introspection-1.0 >= 1.56.0' 2>/dev/null; then
  echo "Warning: pkg-config missing gobject-introspection-1.0; trying PKG_CONFIG_PATH..."
  pcfile="$(find /usr -name 'gobject-introspection-1.0.pc' 2>/dev/null | head -1)"
  if [ -n "$pcfile" ]; then
    export PKG_CONFIG_PATH="$(dirname "$pcfile"):${PKG_CONFIG_PATH:-}"
    echo "Set PKG_CONFIG_PATH=$PKG_CONFIG_PATH"
  else
    echo "Error: gobject-introspection-1.0.pc not found; PyGObject cannot build" >&2
    exit 1
  fi
fi

pip312 dbus-python
pip312 pycairo
pip312 "PyGObject==3.44.2"

# 出厂默认源与构建期同一宏 RK_MIRROR（默认 official）。板上选语言后 UI 仍可改。
echo "Writing product default apt/pip sources (RK_MIRROR=${RK_MIRROR:-official})"
PRODUCT_MIRROR="${RK_MIRROR:-${PRODUCT_MIRROR:-official}}"
case "$PRODUCT_MIRROR" in
  aliyun)
    cp /media/packages/sources.list.aliyun /etc/apt/sources.list
    cat > /etc/pip.conf <<'EOF'
[global]
index-url = https://mirrors.aliyun.com/pypi/simple
trusted-host = mirrors.aliyun.com
proxy =
EOF
    ;;
  tuna|ustc)
    # ustc 成品 apt 列表若无专用文件则用 tuna 模板同结构；优先 tuna 文件
    if [ "$PRODUCT_MIRROR" = "ustc" ] && [ -f /media/packages/sources.list.ustc ]; then
      cp /media/packages/sources.list.ustc /etc/apt/sources.list
    else
      cp /media/packages/sources.list.tuna /etc/apt/sources.list
      [ "$PRODUCT_MIRROR" = "ustc" ] && sed -i 's|mirrors.tuna.tsinghua.edu.cn|mirrors.ustc.edu.cn|g;s|https://|http://|g' /etc/apt/sources.list || true
    fi
    if [ "$PRODUCT_MIRROR" = "ustc" ]; then
      cat > /etc/pip.conf <<'EOF'
[global]
index-url = https://mirrors.ustc.edu.cn/pypi/simple
trusted-host = mirrors.ustc.edu.cn
proxy =
EOF
    else
      cat > /etc/pip.conf <<'EOF'
[global]
index-url = https://pypi.tuna.tsinghua.edu.cn/simple
trusted-host = pypi.tuna.tsinghua.edu.cn
proxy =
EOF
    fi
    ;;
  *)
    PRODUCT_MIRROR=official
    cp /media/packages/sources.list /etc/apt/sources.list
    cat > /etc/pip.conf <<'EOF'
[global]
index-url = https://pypi.org/simple
proxy =
EOF
    ;;
esac
cat /etc/apt/sources.list
mkdir -p /root/.pip /root/.config/pip
cp -f /etc/pip.conf /root/.pip/pip.conf
cp -f /etc/pip.conf /root/.config/pip/pip.conf
mkdir -p /opt/unihiker/pyboardUI
python3 - <<PY
import json, os
p="/opt/unihiker/pyboardUI/config.cfg"
cfg={}
if os.path.isfile(p):
    try:
        cfg=json.load(open(p))
    except Exception:
        cfg={}
cfg["apt_mirror"] = "${PRODUCT_MIRROR}"
cfg["pip_mirror"] = "${PRODUCT_MIRROR}"
json.dump(cfg, open(p,"w"))
print("config mirrors:", cfg.get("apt_mirror"), cfg.get("pip_mirror"))
PY
apt-get update || echo "Warning: apt-get update on product sources failed (retry on board later)"

# 清理 /root/.profile 中的所有 PATH 配置
if [ -f /root/.profile ]; then
  sed -i '/export PATH=/d' /root/.profile
  sed -i '/^PATH=/d' /root/.profile
  echo "✓ Cleared all PATH entries in /root/.profile"
fi

# 运行时 DNS 随 WiFi/DHCP（NetworkManager），不把 8.8.8.8/114 等写死进镜像
rm -f /etc/resolv.conf
ln -sf /run/NetworkManager/resolv.conf /etc/resolv.conf
# debian prepare 可能写过静态 head，清空以免 resolvconf 再灌回去
if [ -f /etc/resolvconf/resolv.conf.d/head ]; then
  : > /etc/resolvconf/resolv.conf.d/head
fi
echo "✓ resolv.conf → NetworkManager (DNS follows WiFi/DHCP)"

fi

rm /root/.bash_history
history -c

# 仅宿主机 chroot 编 rootfs 需要；真机是 aarch64，不必留在产品镜像。
# 必须放在脚本最后：升级过程在 qemu chroot 里跑，删早了后续 apt/pip 会挂。
rm -f /usr/bin/qemu-aarch64-static