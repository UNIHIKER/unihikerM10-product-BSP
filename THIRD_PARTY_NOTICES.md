# Third-Party and Proprietary Notices

This document lists third-party and proprietary materials shipped with the
UNIHIKER M10 product BSP. Original DFRobot / UNIHIKER product source is under
the top-level [LICENSE](LICENSE) (**GPL-2.0-only**) unless noted otherwise.

Full license texts: [LICENSES/](LICENSES/).
GPL/LGPL corresponding source: [docs/SOURCE_OFFERING.md](docs/SOURCE_OFFERING.md).

## 1. Git submodules (separate from top-level GPL-2.0-only)

| Component | Path | License | Notes |
|-----------|------|---------|-------|
| Linux kernel | `kernel/` | GPL-2.0 WITH Linux-syscall-note | Public: https://github.com/UNIHIKER/kernel |
| U-Boot | `u-boot/` | GPLv2 (+ per-file exceptions) | Public: https://github.com/UNIHIKER/u-boot |
| Rockchip binary firmware | `rkbin/` | See `rkbin/LICENSE` | Public: https://github.com/UNIHIKER/rkbin ; see also [LICENSES/Rockchip-Firmware-Redistribution.txt](LICENSES/Rockchip-Firmware-Redistribution.txt) |

## 2. UI fonts (open)

| Component | Path / package | License | Notes |
|-----------|----------------|---------|-------|
| Source Han Sans (Google packaging) | Debian `fonts-noto-cjk`; Tk family `Noto Sans CJK SC` | SIL OFL 1.1 — [LICENSES/OFL-1.1.txt](LICENSES/OFL-1.1.txt) | Installed by `upgrade.sh`; used by `pyboardgui.py`. Same design as Adobe Source Han Sans. |
| Segment7 | `rootfs/product/resource/Segment7-4Gml.otf` | SIL OFL 1.1 | Digit/display font for UI |

## 3. Rockchip host tools (proprietary binaries)

These are **not** covered by `rkbin/LICENSE`. Treat as Rockchip SDK tools.

| Component | Path | Version / notes |
|-----------|------|-----------------|
| afptool | `tools/linux/Linux_Pack_Firmware/rockdev/afptool` | Pack `update.img` |
| rkImageMaker | `tools/linux/Linux_Pack_Firmware/rockdev/rkImageMaker` | Pack `update.img` |
| upgrade_tool (Linux) | `tools/linux/Linux_Upgrade_Tool/` | v2.44 |
| upgrade_tool (Windows) | `tools/windows/upgrade_tool_v2.44.zip` | v2.44 |
| upgrade_tool (macOS) | `tools/mac/upgrade_tool/` | v2.13 |
| ddrbin_tool | `tools/linux/rk_ddrbin_tool/` | Used by `mk-ddr-uart0` / loader path |

See [LICENSES/Proprietary-Binary-Notice.txt](LICENSES/Proprietary-Binary-Notice.txt) and `tools/*/ToolsRelease.txt`.

## 4. Wireless drivers and firmware (M10 product subset)

M10 product builds only **RTL8723DS** Wi-Fi and Realtek HCI UART Bluetooth
(`device/rockchip/common/scripts/mk-wifibt-product.sh`).

| Component | Path | License / notes |
|-----------|------|-----------------|
| RTL8723DS driver | `external/rkwifibt/drivers/rtl8723ds` | Realtek Wi-Fi driver (see file headers; typically GPL-compatible kernel module terms) |
| Bluetooth UART driver | `external/rkwifibt/drivers/bluetooth_uart_driver` | Kernel module; see file headers |
| rtk_hciattach | `external/rkwifibt/tools/rtk_hciattach` | Userspace attach tool |
| RTL8723DS BT firmware | `rootfs/product/firmware/rtlbt/` | Proprietary Realtek firmware; redistributed for device operation only |
| Directory LICENSE | `external/rkwifibt/LICENSE` | Rockchip BSD-style notice for Rockchip-authored portions; **does not** override other rightsholders’ per-file terms |

## 5. Initramfs / recovery GPL and LGPL binaries

| Component | Path | Version | License | Corresponding source |
|-----------|------|---------|---------|----------------------|
| BusyBox | `initramfs/mk/initramfs/bin/busybox` (+ recovery copy) | 1.37.0 (strings: 2025-09-16) | GPL-2.0 | [docs/SOURCE_OFFERING.md](docs/SOURCE_OFFERING.md) |
| e2fsprogs tools | `initramfs/mk/initramfs/sbin/` (`e2fsck`, `resize2fs`, …) | 1.47.2 | GPL-2.0 | [docs/SOURCE_OFFERING.md](docs/SOURCE_OFFERING.md) |
| tslib tools/libs | `rootfs/product/deb/pyboard-lcd/` | ~1.23 (Buildroot recipe; binary built from tslib tree) | programs GPL-2.0+; library LGPL-2.1+ | [docs/SOURCE_OFFERING.md](docs/SOURCE_OFFERING.md) |

## 6. Prebuilt product modules and Cython caches

| Component | Path | License | Notes |
|-----------|------|---------|-------|
| Kernel modules cache | `rootfs/product/modules/6.1.118/` | Same as corresponding kernel / external driver sources | Produced by `./build.sh kernel` / `wifibt`; rebuildable |
| Cython `.so` cache | `rootfs/product/resource/prebuilt/pyboardUI/`, `.../pyboardWeb/` | GPL-2.0-only (same as adjacent product Python sources) | Optional cache; sources under `resource/pyboardUI` / `pyboardWeb` |

## 7. SIoT

SIoT is a **third-party** component (independent of this repository’s product
code). Materials shipped under paths such as `rootfs/product/resource/SIoT/`,
`packages/SIoT042.tar.gz`, and related Python `siot` wheels are **not** covered
by the top-level GPL-2.0-only LICENSE; they follow their **upstream** licenses
and terms. No further in-tree license breakdown is provided here.

Upstream reference: https://github.com/vvlink/SIoT

## 8. Dictionaries and frontend notices

| Component | Path | Notes |
|-----------|------|-------|
| espeak Chinese data | `rootfs/product/resource/espeak/` | Includes data derived from Unihan / CC-CEDICT; retain attribution in those files |
| pyboardWeb JS | `resource/pyboardWeb` build outputs / `*.js.LICENSE.txt` | Retain React and other third-party summaries; full MIT texts also under `LICENSES/MIT.txt` |

## 9. Debian base and Python wheels

- Debian bookworm rootfs snapshot and packages: respective Debian package licenses (dpkg copyright).
- Offline wheels under `rootfs/product/packages/pip*-offline/`: each package’s own license (often in the wheel METADATA / LICENSE). Not individually restated here.

## 10. Contact

Licensing questions for UNIHIKER M10 product materials: https://www.unihiker.com/
