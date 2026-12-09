# 产品定制

在 Debian 12 基础系统上装 Unihiker 的软件、服务和 Python 环境。基础系统在 `rootfs/debian/`，本目录不从零做 rootfs。

正常入口是仓库根目录：

```bash
./build.sh rootfs
```

`./build.sh all` 里的 rootfs 阶段做的是同一件事。`scripts/mk-rootfs-product.sh` 会先准备 `rootfs/debian/binary`，再进入本目录执行 `./make.sh all`，最后把 `modules/` 导入系统并打包 `rootfs.img`。

单独跑本目录的脚本时，`rootfs/debian/binary` 必须已经由基础包解压好。`make.sh` 按脚本位置自动推算 SDK/`binary` 路径，可在任意克隆目录下直接使用。

构建期 apt/pip 与成品出厂默认源统一用宏 **`RK_MIRROR`**（`official`|`aliyun`|`tuna`|`ustc`，默认官方）：

```bash
RK_MIRROR=aliyun ./build.sh rootfs
```

实现：`scripts/mirror-env.sh`。旧的 `APT_MIRROR` / `PIP_INDEX_URL` / `PRODUCT_MIRROR` 仍兼容。板上「系统设置 → 软件源」可再改；首次选中文时 UI 仍会切到阿里。

## make.sh

`./make.sh` 在宿主机上跑。它把本目录绑到 chroot 的 `/media`，再进去执行 `resource.sh` 和 `upgrade.sh`。

| 参数 | 做什么 |
|------|--------|
| `all` 或不传参数 | 挂载、复制资源、完整升级、卸载。日常产品阶段用这个 |
| `tiny` | 同样挂载并复制资源，但 `upgrade.sh` 会跳过安装。现在没有实际用途 |
| `clean` | 只挂载 `proc`、`dev/pts`，并把本目录绑到 `binary/media` |
| `resource` | 只在 chroot 里跑 `resource.sh`。需要已经挂载 |
| `upgrade` | 只在 chroot 里跑完整的 `upgrade.sh`。需要已经挂载 |
| `deb` | 在 chroot 里重打 `deb/out` 的四个包。需要已经挂载。`all` 不会走这一步 |
| `release` | 打印 `/opt/unihiker/Version` 并卸载 |

```bash
cd rootfs/product
./make.sh all
```

以普通用户执行即可；挂载与 chroot 内部步骤会按需调用 `sudo`（与仓库根目录 README 一致）。亦可 `sudo ./make.sh all`。宿主机依赖须事先按根 README 安装；本脚本不再执行宿主机 `apt install` 或 `udevadm`。

`all` 使用 `deb/out` 里已经打好的包，不会重编。要重打时，先 `./make.sh clean` 挂上 `/media`，再在 chroot 里执行 `/media/deb/mkdeb.sh`。

`resource.sh` / `upgrade.sh` 失败时 `make.sh` 会以非零退出码结束，避免上层误以为定制已成功。

中断时 `make.sh` 会卸掉 `binary` 上的 `proc`、`dev/pts`、`sys` 和 `media`。`kill -9` 不会卸。这些挂载还在时删除 `rootfs/debian/binary`，会删到宿主机上的 `rootfs/product`。

```bash
findmnt -R rootfs/debian/binary
# 或：
findmnt | grep rootfs/debian/binary
```

确认无相关子挂载后再删目录。

## upgrade.sh

在 chroot 里执行，工作目录是 `/media`（也就是本目录）。不带参数时做完整安装，带任意参数则几乎什么都不做。

完整安装大致包括：

- 安装 `deb/out` 里的屏幕、触摸、音频、电池、亮度包，并写入开机要加载的模块
- 装 locale、桌面、网络、蓝牙、Samba、VNC 等 apt 包，界面语言为 `zh_CN.UTF-8`
- 系统 Python 3.11 安装 pyboardUI、pyboardWeb、Jupyter 依赖，优先用 `packages/pip311-offline/`。Jupyter 服务端是经典 Notebook 6（`notebook<7`），默认 `python3` 内核注册为 pyenv 的 Python 3.12
- 建立 `ether`、`firstRun`、`zram-setup`、`bluetoothStart`、`PyboardUI`、`PyboardWeb`、`Jupyter`、`SIoT` 等服务
- 打开 NetworkManager，建立 `unihiker-nm-reload.path`（改连接文件后自动重新加载）和 `unihiker-m10-network-migrate.service`（开机导入 `wpa_supplicant.conf`）
- 用 `resource/unihiker_m10_network/build_wheel.py` 打出 `unihiker-m10-network`（导入名 `unihiker_m10_network`），装进 Python 3.11 和 3.12
- 从 `packages/pyenv-offline.tar.gz` 与 `packages/python-3.12.unihiker.tar.gz` 安装 pyenv 与 Python 3.12.7，作为用户默认 Python（实体文件须事先由 `./scripts/packages/fetch.sh` 就位）
- 在 Python 3.12.7 中安装用户库，优先使用 `packages/pip312-offline/`；其中 unihiker 为 `0.0.30.1`，pinpong 为 `0.6.3.2`
- 写入 `/opt/unihiker/Version`（当前为 `v0.5.0`）
- 按 `RK_MIRROR` 写入成品默认 apt/pip 源（默认官方 `packages/sources.list`）

pyboardUI、pyboardWeb 扩展优先使用 `resource/prebuilt/` 缓存；源码变更后会重编并写回。强制重编：

```bash
FORCE_PYBOARDUI_BUILD=1 FORCE_PYBOARDWEB_BUILD=1 ./build.sh rootfs
```

内核模块不在本目录编译。由 `./build.sh kernel` 或 `./build.sh wifibt` 写入 `modules/`，打包 rootfs 时导入。仅更新 `.ko` 后仍须再执行 `./build.sh rootfs`，模块才会进入镜像。

### 网络与离线策略

编译前须在仓库根目录执行 `./scripts/packages/fetch.sh`，将 GitHub Release `packages-v*` 中的 apt/pip/pyenv/Python/SIoT 等资源解压至 `packages/`。

`upgrade.sh` 启动时会预检上述关键文件；安装时**优先离线池**，缺包时再**在线兜底**。若需禁止联网，可在构建/chroot 环境设置 `RK_OFFLINE=1`。宿主机 `/etc/environment` 中的失效代理仍可能导致 chroot 内失败，编译前请清除。

## 目录

| 路径 | 作用 |
|------|------|
| `make.sh` | 宿主机入口：挂载、chroot、收尾 |
| `resource.sh` | 复制界面、示例、deb、模块、蓝牙固件等 |
| `upgrade.sh` | 安装软件、配置服务、安装 Python |
| `deb/` | 四个产品 deb 的源码与已构建的 `out/` |
| `resource/pyboardUI`、`resource/pyboardWeb` | 界面与 Web 源码，在 chroot 内编译为 `.so` |
| `resource/prebuilt/` | 上述扩展的预编译缓存 |
| `resource/unihiker_m10_network` | Wi-Fi/热点 Python 库（nmcli），供 GUI、Web 与用户程序共用 |
| `resource/SIoT` | SIoT 相关资源（运行时包体见下方 `packages/SIoT042.tar.gz`） |
| `resource/examples` | 板上示例 |
| `resource/espeak` | 中文语音数据 |
| （apt）`fonts-noto-cjk` | 思源黑体 / Noto Sans CJK SC（SIL OFL 1.1） |
| `Segment7-4Gml.otf` | 界面数字字体（SIL OFL 1.1） |
| `firmware/rtlbt` | RTL8723DS 蓝牙固件 |
| `modules/6.1.118/` | 内核模块（由 `./build.sh kernel` 更新） |
| `packages/manifest.json` | 离线资源索引（进 git；指向 `packages-v*`） |
| `packages/apt-offline/` | apt 离线 `.deb` 池（**不进 git**；清单为 `packages.list`） |
| `packages/pip311-offline/` | Python 3.11 离线轮子（**实体不进 git**；保留 `requirements.txt`） |
| `packages/pip312-offline/` | Python 3.12 离线轮子（**实体不进 git**；保留 `requirements.txt` / README） |
| `packages/python-3.12.unihiker.tar.gz` 等 | pyenv / Python / SIoT 等单文件资源（**不进 git**） |
| `packages/sources.list*` | 成品镜像 Debian 源模板（进 git） |
| `fetch-apt-offline.sh`、`fetch-pip*-offline.sh` | 维护人员在宿主机重新生成离线池 |

## 离线资源：拉取与更新

### 使用方（编译前）

```bash
# 仓库根目录
./scripts/packages/fetch.sh
```

详见仓库根目录 [README](../../README.md) 与 [`scripts/packages/README.md`](../../scripts/packages/README.md)。

### 维护方（更新池并发布）

1. 按需重新拉取本地池（先清除失效代理；可用 `RK_MIRROR`）：

```bash
unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY all_proxy ALL_PROXY
./rootfs/product/fetch-apt-offline.sh
./rootfs/product/fetch-pip311-offline.sh
./rootfs/product/fetch-pip312-offline.sh
```

2. 打包、写索引并上传 Release：

```bash
./scripts/packages/pack.sh
./scripts/packages/gen-manifest.sh <version>
./scripts/packages/upload.sh <version>
```

3. 提交并推送更新后的 `packages/manifest.json`（以及若有变更的 `packages.list` / `requirements.txt`）。

说明：`dbus-python`、`pycairo`、`PyGObject` 已列入 `pip312-offline/requirements.txt`，但须在系统 `-dev` 包就绪后由 `upgrade.sh` 末段安装；对应 deb 应包含在 apt 离线池中。
