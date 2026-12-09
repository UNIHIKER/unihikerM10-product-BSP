#!/bin/bash

set -x

clean=false
resource=false
deb=false
upgrade=false
release=false
tiny=false
src_img=src_unihiker_v0.3.4.img

# 按脚本位置推算，避免写死另一台机器的 /home/rockchip/rk3308bs
PRODUCT_DIR="$(cd "$(dirname "$0")" && pwd)"
SDK_DIR="$(cd "$PRODUCT_DIR/../.." && pwd)"
CHROOT="$SDK_DIR/rootfs/debian/binary"

# 中止（Ctrl+C / TERM）或正常结束都卸掉 chroot 挂载。
# binary/media 绑的是本目录，挂着就 rm -r binary 会把 rootfs/product 删掉。
cleanup_mounts() {
  _umount_stack() {
    local mnt="$1" i
    for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
      mountpoint -q "$mnt" 2>/dev/null || return 0
      sudo umount "$mnt" 2>/dev/null && continue
      sudo umount -l "$mnt" 2>/dev/null || return 0
    done
  }
  _umount_stack "$CHROOT/media/.git/hooks"
  _umount_stack "$CHROOT/dev/pts"
  _umount_stack "$CHROOT/proc"
  _umount_stack "$CHROOT/sys"
  _umount_stack "$CHROOT/media"
}
trap cleanup_mounts EXIT
trap 'cleanup_mounts; trap - EXIT INT TERM; exit 130' INT
trap 'cleanup_mounts; trap - EXIT INT TERM; exit 143' TERM

# chroot 内 apt 不能依赖宿主机 systemd-resolved stub（127.0.0.53）
sync_chroot_resolv() {
  sudo rm -f "$CHROOT/etc/resolv.conf"
  if [ -r /etc/resolv.conf ]; then
    sudo cp -L /etc/resolv.conf "$CHROOT/etc/resolv.conf" 2>/dev/null \
      || sudo cp /etc/resolv.conf "$CHROOT/etc/resolv.conf"
  fi
  if [ ! -s "$CHROOT/etc/resolv.conf" ] \
      || grep -qE 'nameserver[[:space:]]+127\.0\.0\.' "$CHROOT/etc/resolv.conf" 2>/dev/null; then
    printf '%s\n' "nameserver 8.8.8.8" "nameserver 114.114.114.114" \
      | sudo tee "$CHROOT/etc/resolv.conf" >/dev/null
  fi
}


if [ -z "$1" ] || [ $1 = "all" ]; then
    echo "all"
    clean=true
    resource=true
    deb=false
    upgrade=true
    release=true
    tiny=false
else
    if [ $1 = "tiny" ];then
        echo "tiny"
        clean=true
        resource=true
        deb=false
        upgrade=true
        release=true
        tiny=true
    fi

    if [ $1 = "clean" ]; then
        echo "clean"
        clean=true
    fi

    if [ $1 = "resource" ]; then
        echo "resource"
        resource=true
    fi

    if [ $1 = "deb" ]; then
        echo "deb"
        deb=true
        build=true
        release=true
    fi


    if [ $1 = "upgrade" ]; then
        echo "upgrade"
        upgrade=true
    fi

    if [ $1 = "release" ]; then
        echo "release"
        release=true
    fi

fi

if $clean
then
  [ -d "$CHROOT" ] || { echo "Error: chroot does not exist: $CHROOT"; exit 1; }
  # 宿主机依赖（qemu-user-static / binfmt 等）请按仓库 README 预先安装，
  # 不在此处 apt install / udevadm，避免普通用户无权限时中断流程。
  sudo mkdir -p "$CHROOT/dev/pts" "$CHROOT/proc" "$CHROOT/media" || {
    echo "Error: mkdir chroot mount points failed"; exit 1
  }
  if ! mountpoint -q "$CHROOT/dev/pts" 2>/dev/null; then
    sudo mount -t devpts devpts "$CHROOT/dev/pts" -o gid=5,mode=620 || {
      echo "Error: mount $CHROOT/dev/pts failed"; exit 1
    }
  fi
  if ! mountpoint -q "$CHROOT/media" 2>/dev/null; then
    sudo mount --bind "$PRODUCT_DIR" "$CHROOT/media/" || {
      echo "Error: bind-mount $PRODUCT_DIR -> $CHROOT/media failed"; exit 1
    }
  fi
  if ! mountpoint -q "$CHROOT/proc" 2>/dev/null; then
    sudo mount -t proc /proc "$CHROOT/proc" || {
      echo "Error: mount $CHROOT/proc failed"; exit 1
    }
  fi
  sync_chroot_resolv
fi

if $resource
then
  if ! sudo chroot "$CHROOT" /bin/bash -c 'cd /media && bash ./resource.sh'; then
    echo "Error: resource.sh failed"
    exit 1
  fi
fi

if $deb
then
  if ! sudo chroot "$CHROOT" /bin/bash -c '/media/deb/mkdeb.sh'; then
    echo "Error: deb/mkdeb.sh failed"
    exit 1
  fi
fi


if $upgrade
then
  # 统一镜像宏：从 SDK scripts 解析 RK_MIRROR，再传入 chroot
  if [ -f "$SDK_DIR/scripts/mirror-env.sh" ]; then
    # shellcheck source=/dev/null
    source "$SDK_DIR/scripts/mirror-env.sh"
  fi
  # 清除宿主机失效代理，避免 chroot 内 apt/pip 走死代理；保留 RK_MIRROR 系列
  # LC_ALL=C：避免宿主机 en_US.UTF-8 灌进尚未装全 locale 的 chroot
  local_chroot_env=(env -u http_proxy -u https_proxy -u HTTP_PROXY -u HTTPS_PROXY -u all_proxy -u ALL_PROXY -u ftp_proxy -u FTP_PROXY -u no_proxy -u NO_PROXY
    "LC_ALL=C" "LANG=C" "LANGUAGE=C"
    "RK_MIRROR=${RK_MIRROR:-official}"
    "RK_PIP_INDEX_URL=${RK_PIP_INDEX_URL:-https://pypi.org/simple}"
    "RK_PIP_TRUSTED_HOST=${RK_PIP_TRUSTED_HOST:-}"
    "PRODUCT_MIRROR=${RK_MIRROR:-official}"
    "PIP_INDEX_URL=${RK_PIP_INDEX_URL:-https://pypi.org/simple}"
  )
  [ -n "${RK_PIP_TRUSTED_HOST:-}" ] && local_chroot_env+=("PIP_TRUSTED_HOST=$RK_PIP_TRUSTED_HOST")
  echo "chroot upgrade RK_MIRROR=${RK_MIRROR:-official} pip=${RK_PIP_INDEX_URL:-}"
  if ! sudo "${local_chroot_env[@]}" chroot "$CHROOT" /bin/bash -c 'echo root:dfrobot | chpasswd; sed -i "/#PermitRootLogin prohibit-password/c\PermitRootLogin yes" /etc/ssh/sshd_config'; then
    echo "Error: chroot root/ssh prep failed"
    exit 1
  fi
  if $tiny;then
    if ! sudo "${local_chroot_env[@]}" chroot "$CHROOT" /bin/bash -c 'cd /media && bash ./upgrade.sh tiny'; then
      echo "Error: upgrade.sh tiny failed"
      exit 1
    fi
  else
    if ! sudo "${local_chroot_env[@]}" chroot "$CHROOT" /bin/bash -c 'cd /media && bash ./upgrade.sh'; then
      echo "Error: upgrade.sh failed"
      exit 1
    fi
  fi
fi

if $release
then
  # 旧流程把镜像挂在 /mnt，再把 Version 拷到宿主机 /。
  # 现在 rootfs 就是 debian/binary，upgrade.sh 已写入其中的 /opt/unihiker/Version。
  VER_FILE="$CHROOT/opt/unihiker/Version"
  if [ -f "$VER_FILE" ]; then
    echo "rootfs version: $(cat "$VER_FILE")"
  else
    echo "Warning: $VER_FILE not found"
  fi
  cleanup_mounts
fi
