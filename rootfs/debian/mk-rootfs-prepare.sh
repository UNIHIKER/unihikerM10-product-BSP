#!/bin/bash -e
# 产品阶段调用。基础包 unihiker-bookworm-base-arm64.tar.gz 必须已经存在。
# 解压成 binary/，做用户、网络、overlay、libdrm 和中文字体。不在这里打包。

TARGET_ROOTFS_DIR="binary"
ARCH=arm64
BASE_TARBALL="unihiker-bookworm-base-arm64.tar.gz"
VERSION="${VERSION:-release}"

cd "$(dirname "$0")"

if [ ! -e "$BASE_TARBALL" ]; then
	echo -e "\033[31m Missing $BASE_TARBALL. Run stage 1 first: ./mk-base-debian.sh \033[0m"
	exit 1
fi

# binary 上若还有残留挂载，rm -rf 会删到宿主 bind 进来的内容
assert_no_binary_mounts() {
	if findmnt -n -R "$(pwd)/$TARGET_ROOTFS_DIR" 2>/dev/null | grep -q .; then
		echo -e "\033[31m $TARGET_ROOTFS_DIR still has mounts; refusing to delete. umount first:\033[0m"
		findmnt -R "$(pwd)/$TARGET_ROOTFS_DIR" || true
		exit 1
	fi
}

PREP_MOUNTS=()
cleanup_prep_mounts() {
	local m
	for ((i=${#PREP_MOUNTS[@]}-1; i>=0; i--)); do
		m="${PREP_MOUNTS[$i]}"
		mountpoint -q "$m" 2>/dev/null || continue
		sudo umount "$m" 2>/dev/null || sudo umount -l "$m" 2>/dev/null || true
	done
	PREP_MOUNTS=()
}
trap cleanup_prep_mounts EXIT

# chroot 内不能用 systemd-resolved 的 127.0.0.53；写成普通 resolv.conf
setup_chroot_resolv() {
	local dst="$TARGET_ROOTFS_DIR/etc/resolv.conf"
	sudo rm -f "$dst"
	if [ -r /etc/resolv.conf ]; then
		sudo cp -L /etc/resolv.conf "$dst" 2>/dev/null || sudo cp /etc/resolv.conf "$dst"
	fi
	if [ ! -s "$dst" ] || grep -qE 'nameserver[[:space:]]+127\.0\.0\.' "$dst" 2>/dev/null; then
		printf '%s\n' "nameserver 8.8.8.8" "nameserver 114.114.114.114" \
			| sudo tee "$dst" >/dev/null
	fi
}

echo -e "\033[36m Building for $ARCH ($VERSION) \033[0m"
echo -e "\033[36m Extract $BASE_TARBALL into $TARGET_ROOTFS_DIR \033[0m"
assert_no_binary_mounts
sudo rm -rf "$TARGET_ROOTFS_DIR"
sudo tar -xpf "$BASE_TARBALL"
[ -d "$TARGET_ROOTFS_DIR/etc" ] || {
	echo -e "\033[31m $TARGET_ROOTFS_DIR/etc missing after extract\033[0m"
	exit 1
}

sudo cp -rpf overlay/* "$TARGET_ROOTFS_DIR/"

if compgen -G "overlay-firmware/*" > /dev/null; then
	sudo cp -rpf overlay-firmware/* "$TARGET_ROOTFS_DIR/"
fi

if [ "$VERSION" = "debug" ] && compgen -G "overlay-debug/*" > /dev/null; then
	sudo cp -rpf overlay-debug/* "$TARGET_ROOTFS_DIR/" 2>/dev/null || true
fi

sudo mkdir -p "$TARGET_ROOTFS_DIR/packages/libdrm"
sudo cp -a packages/$ARCH/libdrm/libdrm-common_*.deb packages/$ARCH/libdrm/libdrm2_*.deb \
	"$TARGET_ROOTFS_DIR/packages/libdrm/"

setup_chroot_resolv

sudo mkdir -p "$TARGET_ROOTFS_DIR/proc" "$TARGET_ROOTFS_DIR/dev/pts"
sudo mount -t proc proc "$TARGET_ROOTFS_DIR/proc"
PREP_MOUNTS+=("$TARGET_ROOTFS_DIR/proc")
sudo mount -t devpts devpts "$TARGET_ROOTFS_DIR/dev/pts" -o gid=5,mode=620
PREP_MOUNTS+=("$TARGET_ROOTFS_DIR/dev/pts")

echo -e "\033[36m Change root.....................\033[0m"

# 宿主机 /etc/environment 里的死代理会经 sudo/pam 进 chroot，导致 apt 连 192.168.x:proxy
unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY all_proxy ALL_PROXY ftp_proxy FTP_PROXY \
	no_proxy NO_PROXY 2>/dev/null || true
export http_proxy= https_proxy= HTTP_PROXY= HTTPS_PROXY= all_proxy= ALL_PROXY= ftp_proxy= FTP_PROXY=

# 统一宏 RK_MIRROR（见 scripts/mirror-env.sh）；默认官方
if [ -z "${RK_APT_MIRROR_URL:-}" ]; then
	# shellcheck source=/dev/null
	source "$(cd "$(dirname "$0")/../../scripts" && pwd)/mirror-env.sh" 2>/dev/null \
		|| source "$(cd "$(dirname "$0")/../.." && pwd)/scripts/mirror-env.sh"
fi
_APT_MIRROR="${RK_MIRROR:-official}"
_APT_DEB="${RK_APT_MIRROR_URL:-http://deb.debian.org/debian}"
_APT_SEC="${RK_APT_SECURITY_URL:-http://security.debian.org/debian-security}"
echo -e "\033[36m Build apt mirror: $_APT_MIRROR ($_APT_DEB) \033[0m"
sudo tee "$TARGET_ROOTFS_DIR/etc/apt/sources.list" >/dev/null <<SOURCES
deb ${_APT_DEB} bookworm main contrib non-free non-free-firmware
deb-src ${_APT_DEB} bookworm main contrib non-free non-free-firmware
deb ${_APT_DEB} bookworm-updates main contrib non-free non-free-firmware
deb-src ${_APT_DEB} bookworm-updates main contrib non-free non-free-firmware
deb ${_APT_SEC} bookworm-security main contrib non-free non-free-firmware
deb-src ${_APT_SEC} bookworm-security main contrib non-free non-free-firmware
deb ${_APT_DEB} bookworm-backports main contrib
deb-src ${_APT_DEB} bookworm-backports main contrib
SOURCES
sudo rm -f "$TARGET_ROOTFS_DIR"/etc/apt/sources.list.d/*.list \
	"$TARGET_ROOTFS_DIR"/etc/apt/sources.list.d/*.sources 2>/dev/null || true

ID=$(stat --format %u "$TARGET_ROOTFS_DIR")

# LC_ALL=C：宿主机常是 en_US.UTF-8，而 base 尚未 locale-gen，否则 perl/locale 刷屏
cat << EOF | sudo env -u http_proxy -u https_proxy -u HTTP_PROXY -u HTTPS_PROXY \
	-u all_proxy -u ALL_PROXY -u ftp_proxy -u FTP_PROXY -u no_proxy -u NO_PROXY \
	LC_ALL=C LANG=C LANGUAGE=C \
	chroot "$TARGET_ROOTFS_DIR" /bin/bash -e

# 再次确保 chroot 内无代理（忽略宿主机 /etc/environment）
unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY all_proxy ALL_PROXY ftp_proxy FTP_PROXY
export http_proxy= https_proxy= HTTP_PROXY= HTTPS_PROXY= all_proxy= ALL_PROXY=
export LC_ALL=C LANG=C LANGUAGE=C

# 非交互 apt：本地改过的配置遇包升级时保留（force-confold），避免卡在 Y/N
export DEBIAN_FRONTEND=noninteractive
export APT_LISTCHANGES_FRONTEND=none
mkdir -p /etc/apt/apt.conf.d
cat > /etc/apt/apt.conf.d/99rk-force-conf <<'APTCONF'
Dpkg::Options {
	"--force-confdef";
	"--force-confold";
};
APTCONF

if [ "$ID" -ne 0 ]; then
       find / -user $ID -exec chown -h 0:0 {} \;
fi
for u in \$(ls /home/ 2>/dev/null); do
	chown -h -R \$u:\$u /home/\$u
done

DEFGROUPS="adm,dialout,cdrom,audio,dip,video,plugdev,bluetooth,pulse-access,sudo,systemd-journal,netdev,staff,tty,gpio"
IFS=','
for grp in \$DEFGROUPS; do
	getent group "\$grp" >/dev/null || groupadd "\$grp"
done
unset IFS

if ! id -u unihiker >/dev/null 2>&1; then
	echo "I: create unihiker user"
	adduser --gecos unihiker --disabled-password unihiker
	echo "unihiker:dfrobot" | chpasswd
fi
usermod -a -G \$DEFGROUPS unihiker

# 仅本阶段 chroot 内 apt 临时 DNS；勿写入 resolvconf head（产品阶段会交给 NetworkManager）
if [ ! -f /etc/resolv.conf ] || [ -L /etc/resolv.conf ] \
	|| grep -qE 'nameserver[[:space:]]+127\.0\.0\.' /etc/resolv.conf 2>/dev/null; then
	rm -f /etc/resolv.conf
	printf '%s\n' "nameserver 8.8.8.8" "nameserver 114.114.114.114" > /etc/resolv.conf
fi
mkdir -p /etc/resolvconf/resolv.conf.d
: > /etc/resolvconf/resolv.conf.d/head

apt-get update
apt-get upgrade -y
export APT_INSTALL="apt-get install -fy --allow-downgrades"

sed -i 's/#LogLevel=info/LogLevel=warning/' /etc/systemd/system.conf
sed -i 's/#LogTarget=journal-or-kmsg/LogTarget=journal/' /etc/systemd/system.conf
sed -i "s~\(^ExecStart=.*\)~# \1\nExecStart=-/bin/sh -c '/bin/bash -l </dev/%I >/dev/%I 2>\&1'~" /usr/lib/systemd/system/serial-getty@.service 2>/dev/null || true

\${APT_INSTALL} openssh-server openssh-client vim sudo
echo 'unihiker ALL=(ALL:ALL) ALL' > /etc/sudoers.d/99-unihiker
chmod 440 /etc/sudoers.d/99-unihiker

\${APT_INSTALL} wpasupplicant iw network-manager bluez pulseaudio-module-bluetooth
\${APT_INSTALL} net-tools
echo 'export PATH="\$PATH:/sbin:/usr/sbin"' > /etc/profile.d/unihiker-path.sh

# USB 网卡和蓝牙由产品的 ether.service、bluetoothStart.service 启动。
\${APT_INSTALL} bridge-utils isc-dhcp-server
chmod +x /usr/lib/rk3308bs/usb-rndis-ether.sh /usr/bin/bluetooth-start.sh 2>/dev/null || true
rm -f /etc/systemd/system/multi-user.target.wants/usb-rndis-ether.service
rm -f /usr/lib/systemd/system/multi-user.target.wants/usb-rndis-ether.service
rm -f /etc/systemd/system/multi-user.target.wants/bluetooth-start.service
rm -f /etc/systemd/system/bluetooth.service.d/after-bluetooth-start.conf
systemctl disable usbdevice.service 2>/dev/null || true
systemctl mask usbdevice.service 2>/dev/null || true
rm -f /etc/systemd/system/sysinit.target.wants/usbdevice.service 2>/dev/null || true

systemctl mask NetworkManager-wait-online.service 2>/dev/null || true
systemctl mask systemd-networkd-wait-online.service 2>/dev/null || true
systemctl mask wpa_supplicant-wired@ 2>/dev/null || true
systemctl mask wpa_supplicant-nl80211@ 2>/dev/null || true
systemctl mask wpa_supplicant@ 2>/dev/null || true
rm -f /lib/systemd/system/wpa_supplicant@.service

\${APT_INSTALL} evtest || true

# RK3308BS 没有 GPU。X 由产品脚本安装 fbdev，这里只留 DRM 运行库。
# 本地 pin 的是 2.4.114-1；若 base 已是 +b1，dpkg 会提示 downgrading（预期，可忽略）。
\${APT_INSTALL} /packages/libdrm/libdrm-common_*.deb /packages/libdrm/libdrm2_*.deb

sed -i 's/^# *\(zh_CN.UTF-8\)/\1/' /etc/locale.gen
echo "LANG=zh_CN.UTF-8" >> /etc/default/locale
locale-gen
\${APT_INSTALL} ttf-wqy-zenhei
\${APT_INSTALL} xfonts-intl-chinese

systemctl disable lightdm 2>/dev/null || true
if [ -e /lib/systemd/system/multi-user.target ]; then
	ln -sf /lib/systemd/system/multi-user.target /etc/systemd/system/default.target
fi

sed -i '/by-partlabel\/oem/d; /by-partlabel\/userdata/d' /etc/fstab 2>/dev/null || true
mkdir -p /var/lib/systemd/state
chmod 755 /var/lib/systemd/state

mkdir -p /root
PROFILE_FILE=/root/.profile
[ ! -f "\$PROFILE_FILE" ] && touch "\$PROFILE_FILE"
grep -q "export HOME=" "\$PROFILE_FILE" || echo '[ -z "\$HOME" ] && export HOME=/root' >> "\$PROFILE_FILE"
grep -q "export PATH=" "\$PROFILE_FILE" || echo 'export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin' >> "\$PROFILE_FILE"

rm -rf /var/lib/apt/lists/*
rm -rf /var/cache/
rm -rf /packages/
rm -rf /tmp/pip-unpack-* /tmp/pip-install-* /tmp/pip-ephem-wheel-cache-*

EOF

cleanup_prep_mounts
trap - EXIT

if [ -x ./post-build.sh ]; then
	sudo ./post-build.sh "$(realpath "$TARGET_ROOTFS_DIR")"
fi

echo -e "\033[36m Rootfs prepared: $(realpath "$TARGET_ROOTFS_DIR") \033[0m"
