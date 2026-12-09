# device/rockchip 板级配置

与 RK3576 SDK 类似，将 **U-Boot / Kernel / 分区表** 等板级配置固定在 `device` 目录，与源码树分离。

## 目录结构

```
device/rockchip/
├── .chip -> .chips/rk3308bs-unihiker    # 当前选中板型（由 build.sh 维护）
├── .chips/
│   └── rk3308bs-unihiker/               # Unihiker M10
│       ├── unihiker_defconfig           # 板级变量（主入口）
│       ├── parameter-8G.txt             # GPT 分区表
│       ├── package-file                 # update.img 打包清单
│       ├── kernel/
│       │   ├── config                   # 固定的完整内核 .config
│       │   ├── rk3308_linux_defconfig   # 基准 defconfig
│       │   └── rk3308bs_mipi_display.config  # 可选片段
│       └── u-boot/
│           ├── config                   # 固定的完整 U-Boot .config
│           └── evb-rk3308_defconfig     # 基准 defconfig 参考
└── README.md
```

## 使用方法

```bash
# 选择板型（默认 unihiker）
./build.sh unihiker_defconfig
# 或
./build.sh lunch

# 查看当前板级变量
./build.sh boardinfo

# 编译（自动应用 device 中的 kernel/u-boot 配置）
./build.sh all
```

## 内核（单仓库）

Boot 与 Recovery **共用源码树** `kernel`，但 **配置可分开**（recovery 功能更少、镜像更小）：

| 用途 | 配置文件 | DTB |
|------|----------|-----|
| Boot | `kernel/config` | `rk3308bs-unihikerM10.dtb` |
| Recovery | `kernel/config_recovery` | `rk3308bs-unihikerM10-recovery.dtb` |

首次生成 recovery 配置：

```bash
./build.sh gen-recovery-config   # boot config + recovery.fragment.config
./build.sh kernel-recovery-config   # 可选：menuconfig 再裁剪
./build.sh kernel-recovery-savedefconfig
```

编译 recovery 后会自动把源码树 `.config` 恢复为 boot 配置，避免互相污染。

`kernel-6.1_recovery` 仓库已废弃（现统一使用 `kernel/`）。

## Initramfs（boot / recovery 分开）

| 类型 | 源码目录 | 输出文件 | 打入镜像 |
|------|----------|----------|----------|
| 正常启动 | `initramfs/mk/initramfs/` | `initramfs.cpio.gz` | `boot.img` |
| Recovery | `initramfs/mk/initramfs/` + `recovery-overlay/` | `initramfs_recovery.cpio.gz` | `recovery.img` |

```bash
./build.sh initramfs-boot      # 仅 boot
./build.sh initramfs-recovery  # 仅 recovery（含 fb_menu 编译）
./build.sh initramfs           # 两者都打包
```

与 `boot.cmd` 中 `initrdimg` / `initrdimg_recovery` 文件名一致。

## NS2009 触摸屏（内置）

- 驱动源码：`kernel/drivers/input/touchscreen/ns2009.c`
- 设备树：`rk3308bs-unihikerM10.dts` / `...-recovery.dts` 中 `i2c2` 节点 `nsiway,ns2009`
- 配置：`CONFIG_TOUCHSCREEN_NS2009=y`（`kernel/config` 与 `config_recovery` 均已启用）
- 根文件系统 **无需** 在 `/etc/modules` 加载 `ns2009` 模块；`upgrade.sh` 已去掉该行

独立仓库 `external/ns2009` 仅作历史参考，新编译不再安装其 `.ko`。

## U-Boot 编译与启动方式

### 编译（UART0）

命令名仍是 **`evb-rk3308`**，与原先 `./make.sh evb-rk3308` 一致：

- `CONFIG_DEBUG_UART_BASE=0xFF0A0000`（UART0）
- `CONFIG_DEFAULT_DEVICE_TREE="rk3308-unihikerM10"`

```bash
cd u-boot
make evb-rk3308_defconfig   # 改过 defconfig 后须执行
KCFLAGS="-Wno-error" ./make.sh evb-rk3308
```

### 启动流程（非 Android boot.img）

Unihiker **不使用** Android `boot.img` 头。启动链为：

1. U-Boot：`run rkimg_bootdev` → 从 **mmc p5（boot）** 加载 `boot.scr` → `source`（**不走** `distro_bootcmd`/PXE）
2. `boot.scr` 由 `u-boot/boot.cmd` 生成，内含全部启动逻辑
3. `boot.cmd`：`uEnv.txt` → 正常/恢复模式 → `fatload` 内核/dtb/initrd → `booti`

分区（与 `boot.cmd`）：p4=recovery，p5=boot，p6=rootfs，p7=overlay（**SD=mmc0→`mmcblk0p*`，eMMC=mmc1→`mmcblk1p*`，U 盘→`sda*`**）

**启动介质优先级**（`rkimg_bootdev`）：TF 卡（mmc0，有 Rockchip IDB）→ U 盘（`usb 0`，`rkimgtest` 通过）→ eMMC（mmc1）。三种介质使用 **同一套** `parameter.txt` 分区与 `output/firmware/` 散镜；`update.img` 不能直接 `dd` 整盘到 TF/U 盘。

### TF 启动卡（不经过 MaskRom 切 SD）

RKDevTool 在 MaskRom 下「切换存储到 SD」对本板常失败（Loader 日志 `SdmmcInit=0 NOT PRESENT`），**不要用** `rk_ddrbin_tool` / 切 SD 来制作 TF 卡。

#### eMMC 空白 + 仅 TF 冷启动

启动链：

```text
MaskRom → Loader 从 LBA64 读 idbloader → 读 GPT/uboot → U-Boot → boot.scr
```

- **`flash-sdcard` 在 LBA64 写入 `idbloader.img`**（`mkimage -T rksd` 打包 DDR+miniloader，魔数 `0xFCDC8C3B`），**不是** 裸 `dd MiniLoaderAll.bin`。
- 生成脚本：`./build.sh loader` 或 `./scripts/mk-idbloader.sh`（与 `RK3308MINIALL*.ini` 中 FlashData/FlashBoot 一致）。
- **eMMC 完全空白** 时，插已用新版 `flash-sdcard` 制作的 TF，应能冷启动。
- 串口若只有 **DDR v2.10** 后无输出：idbloader 需 **v2.10 DDR + miniloader_emmc_sd**（`RK3308_IDBLOADER_UART0.ini`），重做 `mk-idbloader` + `flash-sdcard`。
- 若只有 **DDR Version V1.26**：误用了 `emmc_sd_v2.06` DDR（面向 RK3308A），请改用上一条混合 idbloader。
- 若出现 `SdmmcInit=0 NOT PRESENT`：查卡座/信号/检测脚；Unihiker M10 TF 多为常供电，Loader 不认卡时优先查 **空白 eMMC 先被扫死** 或 **miniloader 与 DDR 版本搭配**（见 `RK3308_IDBLOADER_UART0.ini`）。

| 场景 | 建议 |
|------|------|
| 出厂/空白 eMMC，只靠 TF | `sudo ./build.sh flash-sdcard /dev/sdX`（需 **idbloader.img** + 各分区散镜） |
| eMMC 已有固件，做 TF 启动盘 | 同上；有 TF 时 U-Boot 优先 TF（IDB / boot.scr） |
| eMMC 主系统、无 TF | RKDevTool 烧 `update.img` |
| 日常开发 | eMMC 主系统 + TF 可选镜像（双份固件） |

| 方式 | 做法 |
|------|------|
| **A. PC 读卡器** | `./build.sh all` 后 `sudo ./build.sh flash-sdcard /dev/sdX`（GPT + idbloader @ LBA64 + 各 `.img`） |
| **B. 板内写卡** | 先从 eMMC 正常启动，再：`sudo ./scripts/flash-sdcard.sh /dev/mmcblk0` |
| **C. 仅 eMMC** | RKDevTool 烧 `output/firmware/update.img` |

读卡器下用 `lsblk` 确认设备名，**勿选错盘**。卡容量建议 ≥ 16GB（rootfs 分区约 8GiB）。

**若串口出现** `Card did not respond to voltage select!` / `mmc_init: -95` **且** `Boot from SDcard` 但实际是 `mmc 1`：说明 **TF 槽 (U-Boot mmc0) 未起来**，一直在用 **eMMC (mmc1)**；`flash-sdcard` 只更新了 TF 上的 `uboot.img` 时，eMMC 里仍是旧 U-Boot。处理：改 DTS 后 `./build.sh loader`，再 **对 TF 重新 `flash-sdcard`**，并建议 **eMMC 也烧一次 `update.img` 或至少 `uboot` 分区** 以便对比测试。

**插 TF 仍从 eMMC 启动**：确认 TF 已用新版 `flash-sdcard`（含 **idbloader.img**）重做过；U-Boot 亦可用 **boot 分区 `boot.scr`**（`fatload mmc 0:5`）选 TF。需 **新 uboot**（`./build.sh loader`）并写过 **boot.img**。

**烧 `update.img` 后无 TF 无法启动**（`Could not found misc partition`、`Wrong image format for source`）：Loader **atags 仍指向 mmc0（TF 槽）**，空槽无 misc/boot.scr，旧逻辑会误回退到 `mmc dev 0`。已改 U-Boot：无 TF 时 **优先 eMMC (mmc1)**；请 **`./build.sh loader` 后重烧 eMMC 的 uboot 分区或整包 `update.img`**。有 TF 时仍 **mmc0 优先**（与插卡可启动现象一致）。

`boot.img` / `recovery.img` 为 **FAT 镜像**（`mk-boot-fat.sh`），内含 `boot.scr`、`uEnv.txt`、`vmlinuz-*` 等，不是 Android 格式。

Recovery 由 `boot.cmd` 里 `recover=1`（`uEnv.txt` 或按键）进入，从 **recovery** 分区加载 `Image_recovery` 等；**misc 里的 `boot-recovery` 不再触发 `boot_android`**。

已关闭：`CONFIG_ANDROID_BOOTLOADER`、`CONFIG_ANDROID_BOOT_IMAGE`、`CONFIG_CMD_BOOT_ANDROID`。

Linux 内核：`rk3308bs-unihikerM10`（`ttyS0`，1500000）。

## 分区表（parameter）注意

- 默认 `parameter-8G.txt`：**recovery 50MiB**，boot `@0x1D800`，rootfs **8GiB** `@0x56000`（`boot.cmd` 仍用 mmcblk0p5/p6/p7）。
- **修改 parameter 后必须完整烧录** `update.img`（含 parameter），否则 GPT 与镜像错位会导致内核崩溃。

## 修改配置

### 内核

1. 改 `device/rockchip/.chips/rk3308bs-unihiker/kernel/config`（直接编辑）
2. 或在编译后保存：
   ```bash
   ./build.sh kernel-config      # menuconfig
   ./build.sh kernel-savedefconfig  # 写回 device/kernel/config
   ```

### U-Boot / Loader

1. 改 `device/rockchip/.chips/rk3308bs-unihiker/u-boot/evb-rk3308_defconfig`
2. `./build.sh loader` 重新编译

**Loader / Trust**（仅 USB 烧 eMMC / 下载 Boot 时用）：`./build.sh sync-rkbin` + `./build.sh loader`。早期串口 log 需 **ttyS0** 时，loader 构建会用 `rk_ddrbin_tool` 生成 uart0 DDR（与 **TF 卡制作无关**）。

也可在 `u-boot` 内直接 `KCFLAGS="-Wno-error" ./make.sh evb-rk3308`。

若需改用完整 `.config`，在 `unihiker_defconfig` 中设 `RK_UBOOT_USE_DEVICE_CONFIG=y`。

## 新增板型

复制 `rk3308bs-unihiker` 目录，修改 `*_defconfig` 与 kernel/u-boot 配置即可。
