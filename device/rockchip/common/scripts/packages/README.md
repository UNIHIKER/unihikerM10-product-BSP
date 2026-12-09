# 离线资源 Release 工具

将编译依赖（apt / pip / pyenv / Python tarball / SIoT）发布为 GitHub **packages** Release，与刷机固件 tag 分离。实体大文件**不纳入 Git**；仓库仅保留配方与索引。

| Tag | 内容 |
|-----|------|
| `vX.Y.Z` | 固件镜像（另流程上传；可仅刷机） |
| `packages-vX.Y.Z` | 本目录脚本上传的离线资源（供编译） |

索引文件：`rootfs/product/packages/manifest.json`（记录 `packages_tag`、文件名、sha256、大小、解压目标等；**不写死下载 URL**，由 `fetch.sh` 按 GitHub Release 规则拼接）。

**进入 packages Release 的内容：** apt 分卷、pip 分卷、pyenv / Python / SIoT 等单文件。  
**不进入 packages Release（仍留在 git 或另议）：** Debian 基础 rootfs 归档、`sources.list*`、`packages.list`、`requirements.txt`、各 README。

## 使用方：拉包后编译

```bash
git clone --recurse-submodules <repo>
cd unihikerM10-product-BSP
./scripts/packages/fetch.sh
./build.sh all
```

可选环境变量：`GH_REPO=owner/repo` 覆盖 `origin`；`RK_PACKAGES_SKIP_EXISTING=1` 在单文件资产已就位且校验一致时跳过覆盖。

## 维护方：发布资源包

```bash
# 1) 本地池已就绪（按需重新拉取）
./rootfs/product/fetch-apt-offline.sh
./rootfs/product/fetch-pip311-offline.sh
./rootfs/product/fetch-pip312-offline.sh

# 2) 打包 → 写索引 → 上传
./scripts/packages/pack.sh
./scripts/packages/gen-manifest.sh 0.5.0
./scripts/packages/upload.sh 0.5.0   # 需要: gh auth login

# 3) 提交索引（及有变更的配方文件）
git add rootfs/product/packages/manifest.json
git commit -m "packages manifest for v0.5.0"
```

中间产物位于 `rootfs/product/packages/.release-staging/`（已 gitignore）。

## 脚本说明

| 脚本 | 作用 |
|------|------|
| `pack.sh` | 目录池打成约 300MB 的独立 `*.7z`；单文件 tar.gz 原样进入 staging |
| `gen-manifest.sh` | 扫描 staging，写入 `manifest.json` |
| `upload.sh` | 使用 `gh` 上传至 `packages-vX.Y.Z` |
| `fetch.sh` | 读取索引 → 拼接 URL → 下载校验 → 解压/就位 |

依赖：`7z`、`python3`、`curl`、`sha256sum`；上传另需已登录的 `gh`。

## 与 `upgrade.sh` 的关系

产品定制脚本会预检 `/media/packages` 下关键离线资产；安装时**先离线、再在线兜底**。纯离线构建请设置 `RK_OFFLINE=1`。

扩充 `apt-offline/packages.list` 后，请重新执行 `./rootfs/product/fetch-apt-offline.sh`，再 `pack` / `upload`，并更新 `manifest.json`。
