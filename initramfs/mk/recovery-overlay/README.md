# recovery-overlay

叠在公共源 `../initramfs/` 之上，由 `mk-initramfs.sh recovery` 组装后打成 `initramfs_recovery.cpio.gz`。

| 路径 | 说明 |
|------|------|
| `init` | recovery 入口（清 recover 标志、启动 `fb_menu`） |
| `sbin/resize2fs` | 菜单/修复用 |
| `usr/bin/fb_menu` | 预置二进制；有交叉工具链时打包脚本会用 `menu/` 现编结果覆盖 |

不要再维护完整的 `initramfs_recovery/` 源码树；该目录是组装暂存区。
