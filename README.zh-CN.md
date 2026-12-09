# RK3308BS Unihiker M10 SDK

[English](./README.md) | 简体中文

本文说明如何在 **x86_64 Linux** 主机上编译 Unihiker M10 完整固件。产品系统为 Debian 12（bookworm），内核版本为 6.1；设备上 eMMC 对应 `mmc0`，TF 卡对应 `mmc1`。

产品编译入口为仓库根目录下的 `./build.sh`（`build-product.sh` 为其符号链接）。`device/rockchip/common/scripts/build.sh` 仅用于 `make` 与 menuconfig，请勿以其执行产品全量编译。

| 内容 | 仓库 | 分支 |
|------|------|------|
| 本目录除下表三行外的源码 | [unihikerM10-product-BSP](https://github.com/UNIHIKER/unihikerM10-product-BSP) | `main` |
| `kernel/` | [kernel](https://github.com/UNIHIKER/kernel) | `unhikerM10-6.1.118-product` |
| `u-boot/` | [u-boot](https://github.com/UNIHIKER/u-boot) | `unihikerM10-product` |
| `rkbin/` | [rkbin](https://github.com/UNIHIKER/rkbin) | `master` |

其中 `kernel`、`u-boot`、`rkbin` 为本仓库的 Git 子模块。

---

## 使用流程概览

建议按下列顺序完成首次编译与烧录。若仅需刷入现成镜像、不参与编译，请参阅 [仅刷机（不编译）](#仅刷机不编译)。

1. [准备开发环境](#1-准备开发环境)
2. [获取源码](#2-获取源码)
3. [下载编译依赖](#3-下载编译依赖)
4. [首次全量编译](#4-首次全量编译)
5. [烧录](#5-烧录)

增量修改与板级配置等说明见后文相关章节。

Release 约定：固件镜像使用 tag `vX.Y.Z`；编译离线资源使用 tag `packages-vX.Y.Z`。二者勿混用。

---

## 1. 准备开发环境

推荐使用 **x86_64 架构的 Ubuntu 22.04 / 24.04**（或其他相近的 Debian/Ubuntu 发行版）。交叉编译工具链已包含于 `prebuilts/gcc/.../aarch64-none-linux-gnu-`，无需另行安装系统交叉编译器。

- **磁盘空间**：建议预留不少于 **80–100 GB**（源码树数 GB，`update.img` 约 7.5 GB；多次全量编译与打包会同时占用解包目录、中间包与成品空间）。请用 `df -h .` 查看仓库所在文件系统剩余空间。
- **运行身份**：请以普通用户克隆与编译，必要时再使用 `sudo`（rootfs 挂载 / chroot 会提示输入密码）。请勿将仓库置于 `/root/` 下，亦勿长期在 `sudo -i` 等 root 会话中操作（部分环境 umask 过严，易导致 overlay 目录权限过紧，进而在 chroot 中出现 APT 异常）。
- **umask**：克隆与编译前执行 `umask 022`（`umask` 输出应为 `0022` 或 `022`）。若 `rootfs/debian/overlay/etc` 权限已为 `700`，请先执行 `chmod -R a+rX rootfs/debian/overlay` 再编译。
- **权限**：构建 rootfs 阶段需要 `sudo`，将提示输入密码。宿主机依赖须按下列清单**预先安装**；产品定制脚本不再在构建中途执行宿主机 `apt install`。

### 安装软件包

```bash
sudo apt-get update && sudo apt-get install -y \
  git make gcc g++ bc flex bison gawk \
  libssl-dev libgmp-dev libmpc-dev libncurses-dev \
  device-tree-compiler cpio gzip bzip2 rsync curl \
  p7zip-full \
  python-is-python3 lz4 \
  dosfstools e2fsprogs mtools \
  qemu-user-static binfmt-support qemu-utils kpartx pv pigz \
  live-build debootstrap
```

补充说明：

- `lz4`：用于生成 `Image.lz4` / `boot.img`；在 Ubuntu 22.04 上亦可安装过渡包 `liblz4-tool`。
- `p7zip-full`：提供 `7z` 命令，供 `scripts/packages/fetch.sh` 检查依赖并解压编译所需的 `.7z` 离线资源包；即使已有通过校验的缓存，脚本仍会检查该命令。
- `libssl-dev`：Recovery 及内核宿主工具链接 OpenSSL 时需要。
- `live-build`、`debootstrap`：在缺少 Release 基础包、或执行 `./build.sh debian` 重建基础包时需要，并须能访问 Debian 软件源。
- `qemu-user-static`、`binfmt-support`：用于在 x86_64 主机上 chroot 至 ARM64 rootfs。
- `qemu-utils`、`pv`：与历史打包/镜像工具链一并安装；已安装时再次执行上述命令无影响。

| 工具 | 建议版本 | 自检命令 |
|------|----------|----------|
| Python 3 | ≥ 3.6 | `python3 --version` |
| make | ≥ 4.0 | `make -v` |
| lz4 | ≥ 1.7.3 | `lz4 -v` |
| 7z | 安装 `p7zip-full` 后可用 | `7z` |
| qemu-aarch64 | 已注册 | `./initramfs/mk/initramfs/bin/busybox uname -m`（须输出 `aarch64`） |

若构建过程提示 `lz4` 版本过旧（缺少 `favor-decSpeed`），请按 `device/rockchip/common/scripts/check-kernel.sh` 中的说明安装较新版本。

### WSL2 说明

在 WSL2 环境下，仅安装 `qemu-user-static` 通常不足。请先注册 `binfmt_misc`，再构建 rootfs：

```bash
sudo /usr/lib/systemd/systemd-binfmt /usr/lib/binfmt.d/qemu-aarch64.conf
./initramfs/mk/initramfs/bin/busybox uname -m
```

第二条命令须在仓库根目录执行，预期输出为 `aarch64`。若仍出现 `Exec format error`，请先排查 binfmt 注册，勿直接开始构建 rootfs。

除 Linux 侧 `df -h` 外，请同时确认 **WSL 虚拟磁盘（VHDX）所在的 Windows 盘**剩余空间充足（资源管理器或 `Get-PSDrive`）。打包阶段会同时占用解包镜像、中间包与成品；Windows 盘写满或落到慢速盘会导致构建极慢或失败。仓库与 `output/` 宜放在 Linux 文件系统内（如 `~/...`），避免放在 `/mnt/c` 等 Windows 盘挂载点上。

### 软件源（可选）

构建过程与成品镜像的默认 apt / pip 源由环境变量 `RK_MIRROR` 统一控制，默认使用官方源：

| 取值 | 说明 |
|------|------|
| `official`（默认） | Debian 与 PyPI 官方源 |
| `aliyun` / `tuna` / `ustc` | 对应国内镜像 |

```bash
RK_MIRROR=aliyun ./build.sh all
```

旧变量（如 `APT_MIRROR` 等）仍兼容，建议仅设置 `RK_MIRROR`。实现细节见 `scripts/mirror-env.sh`。

---

## 2. 获取源码

```bash
git clone --recurse-submodules git@github.com:UNIHIKER/unihikerM10-product-BSP.git
cd unihikerM10-product-BSP
umask 022
```

亦可使用 HTTPS 克隆；子模块地址以 `.gitmodules` 为准。若 `kernel/`、`u-boot/`、`rkbin/` 为空目录，请执行：

```bash
git submodule update --init
```

子模块将检出主仓库所记录的提交。源码体积较大，克隆前请确认磁盘空间充足。

---

## 3. 下载编译依赖

部分构建所需文件未纳入 Git，须在首次编译前拉取。请在仓库根目录执行：

```bash
./scripts/packages/fetch.sh
```

脚本将按 `rootfs/product/packages/manifest.json` 自 GitHub Release（`packages-v*`）下载并解压至约定目录。若 Release 访问受限，所用账号须具备相应读取权限。

如果已用浏览器手动下载资源，请选择清单中 `packages_tag` 对应的 Release，将文件保留原名、不解压，放入仓库内的 `rootfs/product/packages/.download-cache/`（目录不存在时先创建）。然后在仓库根目录运行 `./scripts/packages/fetch.sh`，脚本会校验并复用缓存，将资源解压或复制到目标目录。若中途失败，请补齐缺失文件后重跑，确认脚本成功退出再开始编译。

维护人员如何打包并上传该 Release，见 [`scripts/packages/README.md`](scripts/packages/README.md)。

---

## 4. 首次全量编译

```bash
./build.sh help
./build.sh all
```

国内网络环境下可指定镜像：

```bash
RK_MIRROR=aliyun ./build.sh all
```

首次执行将自动选用板级配置 `unihiker_defconfig`，无需手动 lunch。

编译成功后，主要产物位于：

- `output/firmware/unihiker_<Version>.md5.<md5>.img`：完整升级包（版本号取自 rootfs 内 `/opt/unihiker/Version`，文件名中的 md5 为该镜像内容校验）
- `output/firmware/update.img`：指向上述版本化文件名的符号链接（兼容既有烧录/脚本路径）
- `output/firmware/`：各分区镜像；`Image` 为指向该目录的符号链接

`./build.sh all` 将依次完成：initramfs、loader、recovery、内核与 boot.img（含 Wi-Fi / 蓝牙外置驱动）、misc、产品 rootfs、固件汇总及升级包打包。recovery 与 boot 共用同一棵 `kernel/` 源码树，boot 阶段在后，结束时该树保持 boot 配置。在已具备基础包的前提下，rootfs 阶段约需一至两小时，其中以 `mkfs.ext4` 生成 `rootfs.img` 往往耗时较长且无进度显示。

---

## 5. 烧录

**eMMC**：使用 RKDevTool 烧录 `output/firmware/` 下的版本化 `.img`，或同目录的 `update.img` 链接。

**TF 卡**：完成编译后，通过读卡器整卡写入。请将下列命令中的 `/dev/sdX` 替换为 `lsblk` 所显示的正确设备节点；写错设备将清空该磁盘全部数据。

```bash
sudo ./build.sh flash-sdcard /dev/sdX
```

在 eMMC 为空时，写入后的 TF 卡可单独冷启动。若开发板已从 eMMC 启动、并在板上对 TF 卡写入，设备节点一般为 `/dev/mmcblk1`，切勿写成 eMMC 的 `mmcblk0`。

分区布局见 [分区与镜像](#分区与镜像)。修改分区表后，必须整包烧录 `update.img`。

---

## 仅刷机（不编译）

预编译刷机整包发布在固件 Release（tag 形如 `vX.Y.Z`），与编译依赖 `packages-vX.Y.Z` 分开存放。

请在仓库 [Releases](https://github.com/UNIHIKER/unihikerM10-product-BSP/releases) 页面查看是否已发布对应版本的 `.img.7z`。若尚无刷机包，请按上文流程自行编译，使用 `output/firmware/update.img` 烧录。

已发布时可按页面说明下载，或使用 GitHub CLI（将 `vX.Y.Z` 与文件名替换为实际发布内容）：

```bash
gh release download vX.Y.Z --repo UNIHIKER/unihikerM10-product-BSP \
  --pattern 'unihikerM10_*.img.7z'
```

解压后使用其中的 `.img` 进行刷机。若文件名中带有 MD5 字段，该值一般为解压后 `.img` 的校验值，而非 `.7z` 压缩包的校验值。仓库内的 `rootfs/debian/unihiker-rootfs.img` 不是刷机整包，请勿误用。

---

## 增量编译

| 命令 | 说明 |
|------|------|
| `./build.sh kernel` | 编译主内核、模块（输出至 `rootfs/product/modules`）及 FAT 格式 `boot.img` |
| `./build.sh loader` | 编译 U-Boot、MiniLoader、trust 及 `idbloader.img` |
| `./build.sh recovery` | 编译 Recovery 内核及 `recovery.img` |
| `./build.sh misc` | 生成 `misc.img` |
| `./build.sh rootfs` | 自基础包重建系统、执行产品定制并打包 `rootfs.img`（与 `rootfs-upgrade` 相同） |
| `./build.sh rootfs-base` | 仅将基础包解压至 `rootfs/debian/binary`，不执行产品定制 |
| `./build.sh debian` | 仅执行第一阶段；若基础包已存在则跳过 |
| `./build.sh updateimg` | 基于现有 `output/firmware/` 散镜重新打包版本化升级镜像（散镜齐全且仅打包失败时可单独重跑；需有 `Version` 或 `binary/.../Version`） |
| `./build.sh wifibt` | 仅重编 Wi-Fi / 蓝牙模块至 `rootfs/product/modules` |
| `./build.sh clean` | 删除 `output/`；不删除 `rootfs/debian/binary` |
| `./build.sh clean-rootfs` | 清理 live-build chroot、基础包、`binary/` 及 rootfs 镜像 |

修改内核或模块后，须再执行 `./build.sh rootfs` 或 `./build.sh all`，方可使新的 `.ko` 进入系统镜像。仅执行 `updateimg` 不会更新 rootfs 内的模块。

---

## 板级配置

板级文件位于 `device/rockchip/.chips/rk3308bs-unihiker/`：

| 文件 | 说明 |
|------|------|
| `unihiker_defconfig` | 板级变量（DTS、分区表、内核配置路径等） |
| `kernel/config` | Boot 内核完整 `.config` |
| `kernel/config_recovery` | Recovery 内核配置 |
| `u-boot/config` | U-Boot `.config` |
| `parameter-8G.txt` | GPT 分区表 |

```bash
./build.sh boardinfo
./build.sh kernel-config
./build.sh kernel-savedefconfig
./build.sh kernel-recovery-config
./build.sh kernel-recovery-savedefconfig
./build.sh uboot-config
./build.sh uboot-savedefconfig
```

`*-savedefconfig` 将当前 `.config` 写回对应板级文件，供后续构建使用。

---

## 分区与镜像

分区表由 `parameter-8G.txt` 定义，顺序为：uboot、trust、misc、recovery（50MiB）、swap（512MiB）、boot（112MiB）、rootfs（8GiB），其后为可自动扩展的 overlayfs。**修改分区表后必须整包烧录 `update.img`**；仅烧录散镜将导致 GPT 与镜像不一致。

boot 与 recovery 分区为 FAT 文件系统，并非 Android boot.img 格式：

- `boot.img`：内核、dtb、`initramfs.cpio.gz`、`boot.scr`、`uEnv.txt`
- `recovery.img`：Recovery 内核、dtb、`initramfs_recovery.cpio.gz`
- `rootfs.img`：ext4

---

## 目录结构

| 路径 | 说明 |
|------|------|
| `kernel/` | Linux 6.1（Boot 与 Recovery 共用） |
| `u-boot/` | U-Boot |
| `rkbin/` | DDR、MiniLoader、trust 等二进制 |
| `rootfs/debian/` | Debian 12 基础包及 chroot 工作目录 `binary/` |
| `rootfs/product/` | 产品定制；由 `make.sh` 在 chroot 中调用 `upgrade.sh` 安装软件并配置服务 |
| `initramfs/` | boot 与 recovery 所用 initramfs |
| `output/firmware/` | 本次编译生成的散镜与 `update.img` |
| `prebuilts/` | 交叉编译工具链 |
| `tools/` | `update.img` 打包、ddrbin 及各平台 `upgrade_tool` |
| `scripts/packages/` | 离线资源包的发布与拉取工具 |
| `oss-sources/` | GPL / LGPL 对应源码说明与占位 |

`binary/` 为编译中间目录，无需纳入版本管理。`scripts`、`debian`、`common`、`Makefile` 等为指向 `device/rockchip` 或 `rootfs/debian` 的符号链接。

---

## 网络管理

完整说明见 [docs/network.md](docs/network.md)。

板上由 NetworkManager 管理 Wi-Fi（`wlan0`）、热点（`p2p0`）及 USB 网卡。通过 USB 线连接主机时使用的 `usb0` / `usb1` / `br0` 仍由 `ether.service` 建立网桥，并由 `isc-dhcp-server` 分配 `10.1.2.x` 地址。

图形界面、Web 及用户程序通过 `unihiker_m10_network`（发行名 `unihiker-m10-network`）操作网络，内部调用 `nmcli`。该库已分别安装于系统 Python 3.11 与 pyenv 的 Python 3.12 环境中。

---

## 安全说明

本产品面向教学与开发场景，默认配置偏重使用便利。**请勿**在不可信网络或公网环境中直接暴露板载服务：

- **Jupyter**：默认空 token，请勿对公网开放。
- **Samba / VNC**：出厂口令便于 Mind+ 等工具对接；仅建议在可信实验室网络中使用，并尽快修改口令。
- **SIoT TLS**：制镜阶段不保留私钥；设备首次运行（`firstRun`）时为每台设备生成自签证书。详见 `rootfs/product/resource/SIoT/TLS_KEYS.md`。
- **SSH host key**：`firstRun` 将删除镜像内预置 host key，并执行 `ssh-keygen -A` 重新生成。
- 设备上另有 `/opt/unihiker/SECURITY.txt`（于首次启动时写入）。
- 默认未启用防火墙。

接入公共网络前，请自行核查相关服务状态与默认口令。

---

## 常见问题

**U-Boot 打包时出现 `function strtonum never defined` 怎么办？**

U-Boot 打包脚本通过 `awk` 调用 GNU 扩展 `strtonum()`，Ubuntu / Debian 上常见的 `mawk` 不支持它。安装上方依赖清单中的 `gawk` 后，先检查当前的 `awk`：

```bash
printf '%s\n' 0xff | awk '{ print strtonum($0) }'
```

如果输出 `255`，无需切换。如果仍报上述错误，可在编译主机上将默认 `awk` 切换为 `gawk`：

```bash
sudo update-alternatives --set awk /usr/bin/gawk
```

此命令会修改宿主机的默认 `awk`，但不会卸载 `mawk`。切换后重复检查，确认输出 `255`，再运行编译。

**未生成 `rootfs/debian/binary` 时能否编译？**  
可以。执行 `./build.sh rootfs` 或 `./build.sh all` 时，若本地已有基础包归档则解压生成该目录；否则将进入 live-build 流程（须已安装 `live-build` / `debootstrap`，并能访问 Debian 软件源）。

**rootfs 阶段耗时较长，能否跳过？**  
不能依赖“目录中已有 `binary`”而跳过。当前 `rootfs` 目标每次均会解压基础包（或先完成 live-build）并重新执行产品定制。若仅修改内核且暂不需要更新系统镜像，可单独执行 `./build.sh kernel`。

**apt 无法连接，或误用失效代理？**  
`mk-rootfs-prepare.sh` 在 `sudo chroot` 中执行 `apt-get update`，而 sudo 会读取 `/etc/environment`。若其中存在失效的 `http_proxy` 等变量，请清除后再编译。

**可否删除 `rootfs/debian/binary` 后重新生成？**  
可以，但须先确认该目录下**所有子挂载**已卸掉。若 `proc`、`dev/pts` 或 `binary/media` 仍处于挂载状态即删除目录，可能误删宿主机上的 `rootfs/product`。`make.sh` 正常结束或捕获到中断信号时会卸载相关挂载；以 `kill -9` 中断则不会。

```bash
# 检查 binary 下是否仍有挂载（勿只看 findmnt 对 binary 自身是否有输出）
findmnt -R rootfs/debian/binary
# 或：
findmnt | grep rootfs/debian/binary
```

确认无相关挂载后再删除。随后执行 `./build.sh rootfs` 将自基础包重新生成。

**散镜已齐、仅升级包打包失败，能否只重打包？**  
可以。在 `output/firmware/` 中已有 `MiniLoaderAll.bin`、`uboot.img`、`trust.img`、`misc.img`、`recovery.img`、`boot.img`、`rootfs.img`、`parameter.txt` 等散镜的前提下，直接执行 `./build.sh updateimg` 即可，无需重跑完整 `./build.sh all`。产物名为 `unihiker_<Version>.md5.<md5>.img`，并更新 `update.img` 符号链接；版本优先读 `output/firmware/Version`（rootfs 阶段写入），否则读 `rootfs/debian/binary/opt/unihiker/Version`。内存充足时脚本会优先把中间包放到 `/dev/shm`；亦可设置 `RK_UPDATE_TMPDIR=/path/to/fast/dir` 指定高速临时目录（须有足够剩余空间）。

---

## 许可证与第三方说明

| 文档 | 说明 |
|------|------|
| [LICENSE](LICENSE) | 自有产品脚本与应用源码默认采用 **GPL-2.0**（UNIHIKER），第三方组件除外 |
| [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) | 子模块、固件、Rockchip 工具、字体等边界说明 |
| [LICENSES/](LICENSES/) | 常用许可证全文 |
| [docs/SOURCE_OFFERING.md](docs/SOURCE_OFFERING.md) | BusyBox / e2fsprogs / tslib 等对应源码获取方式 |
| [docs/RELEASE_CHECKLIST.md](docs/RELEASE_CHECKLIST.md) | Release 校验、扫描与抽查清单 |
| [scripts/packages/README.md](scripts/packages/README.md) | 离线资源包的打包、上传与按索引拉取 |
| [oss-scripts/](oss-scripts/) | `gen-release-inventory.sh`、`secret-scan.sh` 等 |
