# Python 3.12 离线轮子

本目录存放 pyenv Python 3.12 所用离线包（`.whl` / sdist）。**实体文件不纳入 Git**，由 GitHub Release `packages-v*` 提供；配方清单为同目录 `requirements.txt`。

## 常规：按索引拉取（推荐）

在仓库根目录执行（需已提交的 `../manifest.json`）：

```bash
./scripts/packages/fetch.sh
```

脚本会将分卷解压至本目录及其他约定路径。说明见 [`scripts/packages/README.md`](../../../../scripts/packages/README.md)。

## 维护：重新生成离线池

在可访问 PyPI 的宿主机上预拉（请先清除失效代理）：

```bash
unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY all_proxy ALL_PROXY
./rootfs/product/fetch-pip312-offline.sh
```

可选：`RK_MIRROR=aliyun ./rootfs/product/fetch-pip312-offline.sh`。

`fetch-pip312-offline.sh` 对没有 aarch64 轮子的包会下载 sdist，并使用 `--no-deps`。因此如 `pyautogui` 的传递依赖（`pymsgbox`、`pytweening` 等）必须写入 `requirements.txt`，否则离线安装会缺依赖。

生成或更新池后，请再执行 `./scripts/packages/pack.sh` 与 `gen-manifest.sh` / `upload.sh`，发布新的 `packages-v*`。

## 与 `upgrade.sh` 的关系

产品定制阶段优先使用本目录的 `--find-links` 离线安装；缺包时默认再尝试在线源。纯离线构建可设置 `RK_OFFLINE=1`。

`dbus-python` / `pycairo` / `PyGObject` 已写入 `requirements.txt`，须在系统 `-dev` 就绪后由 `upgrade.sh` 末段安装。
