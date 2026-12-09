# Python 3.11 离线轮子

本目录存放系统 Python 3.11（pyboardUI / pyboardWeb / Jupyter 服务端）所用离线包。**实体文件不纳入 Git**，由 GitHub Release `packages-v*` 提供；配方清单为同目录 `requirements.txt`。

## 常规：按索引拉取（推荐）

在仓库根目录执行：

```bash
./scripts/packages/fetch.sh
```

说明见 [`scripts/packages/README.md`](../../../../scripts/packages/README.md)。

## 维护：重新生成离线池

```bash
unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY all_proxy ALL_PROXY
./rootfs/product/fetch-pip311-offline.sh
```

可选：`RK_MIRROR=aliyun ./rootfs/product/fetch-pip311-offline.sh`。

更新池后请执行 `./scripts/packages/pack.sh` 与 `gen-manifest.sh` / `upload.sh`，并提交新的 `manifest.json`。

## 与 `upgrade.sh` 的关系

产品定制阶段优先使用本目录离线安装；缺包时默认再尝试在线源。纯离线可设置 `RK_OFFLINE=1`。

Jupyter 使用经典 Notebook 6（`notebook<7`）。用户代码内核注册为 pyenv 的 Python 3.12。
