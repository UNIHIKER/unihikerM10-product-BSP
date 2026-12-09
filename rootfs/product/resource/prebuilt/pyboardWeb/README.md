# pyboardWeb 预编译缓存

`upgrade.sh` 会把 cn/en 的 `app*.so` 缓存在：

- `cn/app.cpython-311-aarch64-linux-gnu.so`
- `en/app.cpython-311-aarch64-linux-gnu.so`

（实际后缀以板内 python3.11 为准。）源码未更新则跳过 Cython。

强制重编：

```bash
FORCE_PYBOARDWEB_BUILD=1 ./build.sh rootfs-upgrade
```
