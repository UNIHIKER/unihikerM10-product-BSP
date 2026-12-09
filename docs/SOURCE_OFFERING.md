# Corresponding Source Offering (GPL / LGPL)

This BSP ships certain GPL-2.0 / LGPL-2.1 binaries. This document describes
how to obtain the corresponding source for those components.

Offer duration: while this product BSP is distributed, and for at least three
(3) years after the last binary distribution of a given release, DFRobot /
UNIHIKER will provide the corresponding source as described below (or via a
GitHub Release asset named `oss-sources-*.tar.*` when attached to a release).

## BusyBox 1.37.0

| Item | Value |
|------|-------|
| Binary | `initramfs/mk/initramfs/bin/busybox` (and recovery initramfs copy) |
| Identified version | BusyBox v1.37.0 (build stamp in binary: 2025-09-16 09:22:49 UTC) |
| License | GPL-2.0 — [LICENSES/GPL-2.0.txt](../LICENSES/GPL-2.0.txt) |
| Upstream tarball | https://busybox.net/downloads/busybox-1.37.0.tar.bz2 |
| Alternate source | BusyBox git tag `1_37_0` (e.g. mirror/busybox); or Debian `busybox` source package for the closest packaged 1.37.x |
| Buildroot recipe in tree | `initramfs/buildroot/package/busybox/` (reference only) |
| In-tree inventory | `oss-sources/busybox-1.37.0.applets.txt` (do not require the tarball in git) |

**Applet inventory (from the shipped binary):**

- [oss-sources/busybox-1.37.0.applets.txt](../oss-sources/busybox-1.37.0.applets.txt) — `busybox --list` via qemu-aarch64 (279 applets)
- [oss-sources/busybox-1.37.0.initramfs-symlinks.txt](../oss-sources/busybox-1.37.0.initramfs-symlinks.txt) — symlinks installed in product initramfs
- [oss-sources/gen-busybox-config.sh](../oss-sources/gen-busybox-config.sh) — helper to produce `busybox-1.37.0.config` from upstream sources + applet list

**Config note:** The checked-in Buildroot defconfig is not proven bit-identical
to the shipped AArch64 binary. Generate a working `.config` with
`oss-sources/gen-busybox-config.sh /path/to/busybox-1.37.0`, cross-compile
static AArch64, and compare `--list` to `busybox-1.37.0.applets.txt`.

## e2fsprogs 1.47.2

| Item | Value |
|------|-------|
| Binaries | `initramfs/mk/initramfs/sbin/e2fsck`, `resize2fs`, `mke2fs` / `mkfs.ext*`, related helpers |
| Identified version | 1.47.2 (from `e2fsck` strings) |
| License | GPL-2.0 |
| Upstream | https://git.kernel.org/pub/scm/fs/ext2/e2fsprogs.git (tag `v1.47.2`) |
| Debian package reference | bookworm `e2fsprogs` 1.47.0-ish line; product binary reports 1.47.2 |

Obtain the v1.47.2 release tarball or git tag and cross-build the listed
utilities for AArch64. No product-local patch set is tracked in this repository
for these binaries.

## tslib (~1.23)

| Item | Value |
|------|-------|
| Binaries / libs | `rootfs/product/deb/pyboard-lcd/usr/bin/ts_*`, `usr/lib/.../ts0/*.so`, `tslib_drv.so` |
| Recipe version | Buildroot `TSLIB_VERSION = 1.23` in `initramfs/buildroot/package/tslib/tslib.mk` |
| License | Programs: GPL-2.0+; library: LGPL-2.1+ — see [LICENSES/](../LICENSES/) |
| Upstream | https://github.com/libts/tslib/releases/tag/1.23 |

Cross-build tslib 1.23 for AArch64 and package into the `pyboard-lcd` deb layout.
Product-specific packaging lives under `rootfs/product/deb/pyboard-lcd/`.

## How to request a source archive

If a Release does not yet attach `oss-sources`, open an issue or contact
https://www.unihiker.com/ referencing this document and the BSP git tag /
commit SHA you received. We will provide BusyBox / e2fsprogs / tslib
corresponding source (and any product patches once recorded) for that release.
