# UNIHIKER M10 Product BSP

English | [简体中文](./README.zh-CN.md)

This board support package builds firmware for the RK3308BS-based UNIHIKER M10. The firmware uses Debian 12 (bookworm) and Linux 6.1.

## Build from source

The [full build guide (Chinese)](./README.zh-CN.md) is the reference for the current dependency list, build steps, and troubleshooting.

1. **Prepare the host.** Use an x86_64 Linux host; Ubuntu 22.04 or 24.04 is recommended. Build as a regular user with interactive `sudo` available for the root filesystem stage. Follow the [host setup and package installation instructions](./README.zh-CN.md#1-准备开发环境) before building.
2. **Get the source.** Follow the [clone instructions](./README.zh-CN.md#2-获取源码) to check out the repository and its three submodules (`kernel`, `u-boot`, and `rkbin`) at the revisions pinned by the BSP.
3. **Fetch the build assets.** Run `./scripts/packages/fetch.sh` from the repository root. It uses the [package manifest](./rootfs/product/packages/manifest.json) to find the `packages-v*` Release. If the Release requires sign-in, download the assets with an account that has access and use the [local cache instructions](./README.zh-CN.md#3-下载编译依赖). Firmware Releases (`v*`) are separate from these build assets.
4. **Build the firmware.** From the repository root, run:

   ```bash
   ./build.sh all
   ```

   Use the root `build.sh`, not the generic Rockchip SDK build script. A successful build produces a versioned upgrade image under `output/firmware/`; `output/firmware/update.img` points to it. See the [full build instructions](./README.zh-CN.md#4-首次全量编译) for details.

## Flash the firmware

If you only need a firmware image, check [Releases](https://github.com/UNIHIKER/unihikerM10-product-BSP/releases) for a prebuilt package and follow the [flash-only instructions](./README.zh-CN.md#仅刷机不编译). For your own build, see the [eMMC and TF card instructions](./README.zh-CN.md#5-烧录).

**Writing a TF card erases the selected disk.** Use `lsblk` to verify that the target is the intended card, not the host disk or the board's eMMC.

## Contributing

Issues and pull requests are welcome. Include enough context to reproduce an issue or verify a change.

## Security

The image is intended for education and development. Do not expose the board's services to untrusted networks. Jupyter has no token by default, Samba and VNC ship with default passwords, and the firewall is not enabled by default. See the [full security notes](./README.zh-CN.md#安全说明).

## Licensing

See [LICENSE](./LICENSE) for the product code, [THIRD_PARTY_NOTICES.md](./THIRD_PARTY_NOTICES.md) for third-party terms, and [Source Offering](./docs/SOURCE_OFFERING.md) for corresponding source information.
