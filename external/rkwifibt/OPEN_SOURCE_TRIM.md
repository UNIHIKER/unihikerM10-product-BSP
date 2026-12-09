# rkwifibt open-source trim (UNIHIKER M10)

This tree is a **product-only subset** of Rockchip `rkwifibt` for UNIHIKER M10.

## Kept

| Path | Role |
|------|------|
| `drivers/rtl8723ds` | Wi-Fi module → `RTL8723DS.ko` |
| `drivers/bluetooth_uart_driver` | BT HCI UART → `hci_uart.ko` |
| `tools/rtk_hciattach` | Userspace attach for RTL8723DS BT |
| `firmware/realtek/` | Realtek firmware blobs (supplement; product also ships `rootfs/product/firmware/rtlbt/`) |
| `LICENSE` | Rockchip BSD-style notice for Rockchip-authored portions only |

## Removed

| Path | Reason |
|------|--------|
| `drivers/infineon/` | Separate written-license / proprietary driver sources |
| `firmware/infineon/`, `firmware/broadcom/` | Proprietary / confidential firmware & NVRAM |
| `drivers/bcmdhd`, `drivers/aic*`, `drivers/rk960`, unused `rtl88*`, `bluetooth_usb_driver` | Not built by M10 product scripts |
| `firmware/aic`, `firmware/rockchip` | Not used by M10 product path |

## Build entry

`device/rockchip/common/scripts/mk-wifibt-product.sh` only builds the kept drivers.
Generic `post-wifibt.sh` exits early for Infineon/Broadcom module selections when those trees are absent.

`LICENSE` here does **not** override other rightsholders’ per-file terms for remaining third-party code or firmware.
