# pyboardUI 预编译缓存

`upgrade.sh` 在 chroot 里编 Cython 很慢。首次成功编译后会把
`pyboardgui.cpython-311-aarch64-linux-gnu.so`（实际后缀以本机 python3.11 为准）
写到本目录；下次 `rootfs-upgrade` 若源码未更新则直接复用。

强制重编：

```bash
FORCE_PYBOARDUI_BUILD=1 ./build.sh rootfs-upgrade
```
