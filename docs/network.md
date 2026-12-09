# UNIHIKER M10 网络管理方案

本文说明 v0.5.0 起板上的网络由谁管理、配置放在哪里、怎么用命令行、配置文件和 Python 接口操作，以及编译时这些东西是怎么装进镜像的。

## 总览

板上的 Wi-Fi、热点和 USB 外接网卡统一交给 NetworkManager。GUI、Web 和用户程序都通过 Python 库 `unihiker_m10_network` 调用 `nmcli`，所以命令行、配置文件、界面看到的是同一份数据。

USB 线连电脑的那张虚拟网卡（RNDIS/ECM）不归 NetworkManager 管，沿用原来的网桥加 `isc-dhcp-server`。

```text
              ┌──────────── nmcli / nmtui ────────────┐
              │                                        │
GUI (pyboardUI) ─┐                                     │
Web (pyboardWeb) ─┼─→ unihiker_m10_network ─→ nmcli ─→ NetworkManager ─→ wpa_supplicant (D-Bus)
用户程序 ────────┘                                │
                                                  ├─ wlan0  连路由器（DHCP 客户端）
手改 /etc/NetworkManager/system-connections ─────┤
                                                  ├─ p2p0   热点（dnsmasq 分地址，nftables NAT）
                                                  └─ enx*/eth*  USB 外接网卡（默认 DHCP）

ether.service ─→ usb0 (RNDIS) + usb1 (ECM) ─→ br0 10.1.2.3 ─→ isc-dhcp-server
```

| 接口 | 用途 | 管理者 | 地址 |
|------|------|--------|------|
| `wlan0` | 连接路由器 | NetworkManager | DHCP 获取 |
| `p2p0` | Wi-Fi 热点，可与 `wlan0` 同时工作 | NetworkManager（连接名 `Hotspot`） | `192.168.123.1/24`，给手机分 `192.168.123.x` |
| `enx*` / `eth*` | USB 外接网卡 | NetworkManager（自动建有线连接） | DHCP 获取 |
| `usb0`、`usb1`、`br0` | USB 线连电脑 | `ether.service` + `isc-dhcp-server` | `br0` 为 `10.1.2.3/24`，给电脑分 `10.1.2.101`–`200` |

Wi-Fi 芯片是 RTL8723DS。驱动在 `wlan0` 之外还提供 `p2p0`，热点跑在 `p2p0` 上，所以开热点不需要断开 `wlan0`。板上已验证：`wlan0` 连着路由器时开热点，两者同时在线，手机能从热点拿到地址，USB 线连电脑那一路也不受影响。

## 为什么改成 NetworkManager

v0.5.0 之前，GUI 和 Web 各自用 `wpa_cli` 操作一个绑在 `wlan0` 上的 `wpa_supplicant`，自己改 `wpa_supplicant.conf`，自己调 `dhclient`，热点再在 `p2p0` 上另起一个 `wpa_supplicant`。问题是：

- 三处代码同时改一份配置，没有常驻进程负责断线重连和 DHCP 续约；
- `nmcli`、`nmtui` 这些 Linux 用户熟悉的工具不能用；
- USB 外接网卡插上没人管，拿不到地址。

改成 NetworkManager 后，命令行和 Linux 发行版一致，界面也只是 NetworkManager 的另一个前端。

## 板上的配置

### 服务

| 服务 | 作用 |
|------|------|
| `NetworkManager.service` | 管理 `wlan0`、`p2p0`、USB 外接网卡，开机启用 |
| `wpa_supplicant.service` | Debian 原版单元，只提供 D-Bus 接口给 NetworkManager，不再自己绑 `wlan0` |
| `ether.service` | 建 USB gadget（RNDIS + ECM）和网桥 `br0` |
| `isc-dhcp-server.service` | 只在 `br0` 上分配地址 |
| `unihiker-nm-reload.path` | 监视连接文件目录，改动后自动修正权限并重新加载 |
| `unihiker-m10-network-migrate.service` | 开机时把 `wpa_supplicant.conf` 导入成连接文件（文件存在时才运行） |

`NetworkManager-wait-online.service` 保持关闭，开机不等网络。

### `/etc/NetworkManager/conf.d/10-unihiker.conf`

```ini
[main]
plugins=keyfile

[keyfile]
unmanaged-devices=interface-name:br0;interface-name:usb0;interface-name:usb1

[device]
wifi.scan-rand-mac-address=no

[device-p2p0]
match-device=interface-name:p2p0
allowed-connections=id:Hotspot
```

- `unmanaged-devices`：USB 线连电脑的网桥和两张 gadget 网卡不归 NetworkManager 管。
- `wifi.scan-rand-mac-address=no`：扫描时不随机 MAC。`wlan0` 的 MAC 由驱动按 `/data/wifimac.txt` 设置（`firstRun.sh` 按 CPU 序列号生成）。
- `[device-p2p0]`：`p2p0` 只允许跑名为 `Hotspot` 的连接，避免客户端连接落到 `p2p0` 上。

### 已保存的 Wi-Fi

每个网络是 `/etc/NetworkManager/system-connections/` 下的一个 `.nmconnection` 文件。目录权限 700，文件必须 root 所有、权限 600，否则 NetworkManager 不读。

```ini
# /etc/NetworkManager/system-connections/Home.nmconnection
[connection]
id=Home
type=wifi
interface-name=wlan0
autoconnect-priority=20

[wifi]
ssid=Home

[wifi-security]
key-mgmt=wpa-psk
psk=12345678

[ipv4]
method=auto
```

- `interface-name=wlan0`：客户端连接固定在 `wlan0`。
- `autoconnect-priority`：越大越优先，范围 -999 到 999。只在自动选网时生效，已经连上的网络不会因为附近出现更高优先级的网络而切换。

手工编辑或新增文件后，`unihiker-nm-reload.path` 会运行 `/usr/local/sbin/unihiker-nm-reload`：把文件改成 root 所有、权限 600，再执行 `nmcli connection reload`。不需要重启。

### 导入 wpa_supplicant.conf

习惯树莓派旧做法的，可以把 `wpa_supplicant.conf` 放到 `/etc/wpa_supplicant/wpa_supplicant.conf` 后重启。`unihiker-m10-network-migrate.service` 在 NetworkManager 启动前运行 `python3.11 -m unihiker_m10_network.migrate`：

- 每个 `network={...}` 生成一个连接文件，带上 SSID、密码、`priority`、`scan_ssid=1`（隐藏网络）；
- 支持 `WPA-PSK`（明文密码或 64 位十六进制）和开放网络，`WPA-EAP`、WEP 跳过；
- 已经存在同名 SSID 的不重复导入；
- 导入后原文件改名为 `wpa_supplicant.conf.migrated`，下次开机不再运行。

### 热点

热点是一个名为 `Hotspot` 的 NetworkManager 连接：

| 项 | 值 |
|----|----|
| 接口 | `p2p0` |
| 模式 | AP，2.4GHz（`band bg`），默认信道 6 |
| 地址 | `ipv4.method shared`，`192.168.123.1/24`，IPv6 关闭 |
| 分配地址 | NetworkManager 起的 dnsmasq，租约在 `/var/lib/NetworkManager/dnsmasq-p2p0.leases` |
| 共享上网 | NetworkManager 用 nftables 做 NAT，出口是当前的上行（`wlan0` 或 USB 网卡） |
| 自动启动 | 否，由 GUI 按设置开关 |

加密方式：

| `security` | proto / pairwise / group | GUI 里的名字 |
|-----------|-------------------------|--------------|
| `wpa2` | `rsn` / `ccmp` / `ccmp` | WPA2 |
| `wpa-wpa2` | `wpa,rsn` / `tkip,ccmp` / `tkip` | WPA/WPA2 |
| `wpa` | `wpa` / `tkip` / `tkip` | WPA |
| `open` | 无密码 | — |

GUI 的热点名称、密码、加密方式仍然保存在 `/opt/unihiker/pyboardUI/config.cfg`（`apName`、`apPassword`、`apProto`），每次开热点前写进 `Hotspot` 连接。`config.cfg` 里 `ap` 为 `true` 时，开机自动开热点。

## 命令行

和普通 Linux 一样：

```bash
nmcli dev                                             # 各接口状态
nmcli dev wifi list ifname wlan0                      # 扫描
nmcli dev wifi connect <SSID> password <密码> ifname wlan0
nmcli con show                                        # 已保存的连接
nmcli con mod <名称> connection.autoconnect-priority 20
nmcli con down <名称>                                 # 断开
nmcli con delete <名称>                               # 忘记
nmcli radio wifi off                                  # 关整个射频（热点也会停）
nmcli con up Hotspot                                  # 开热点
nmtui                                                 # 文本界面
```

连接 Wi-Fi 时写上 `ifname wlan0`。

## Python 接口 unihiker_m10_network

发行名（PyPI / `pip install`）为 `unihiker-m10-network`，导入名为 `unihiker_m10_network`。源码在 `rootfs/product/resource/unihiker_m10_network/`，系统 Python 3.11（GUI、Web）和 pyenv 的 Python 3.12（用户程序）都装了。只依赖标准库，内部调用 `LANG=C.UTF-8 nmcli -t -e yes ...` 并解析输出，中文 SSID 和带冒号的 SSID 都能正确处理。包已按可上传 PyPI 的布局准备（`pyproject.toml` + wheel），镜像构建时用 `build_wheel.py` 离线打 wheel，不实际上传。

```python
from unihiker_m10_network import wifi, hotspot

for ap in wifi.scan():
    print(ap.ssid, ap.signal, ap.security)

wifi.connect("Home", "12345678")
print(wifi.status())

hotspot.configure(ssid="MyUnihiker", password="12345678", security="wpa2")
hotspot.start()
print(hotspot.status().clients)
```

### wifi

| 函数 | 说明 |
|------|------|
| `status()` | 返回 `Status(enabled, state, ssid, signal, ip, connection)`。`state` 为 `connected`、`connecting`、`disconnected`、`disabled`、`unavailable` 等 |
| `is_enabled()` | 射频开着且 `wlan0` 允许自动连接时为真 |
| `enable()` | 打开射频，允许 `wlan0` 自动连接，并立即连最合适的已保存网络 |
| `disable(radio=False)` | 默认只断开 `wlan0` 并禁止它自动重连，热点不受影响；`radio=True` 关整个射频，热点也会停 |
| `scan(rescan=True, dedupe=True, include_hidden=False)` | 扫描 `wlan0`。返回 `AccessPoint(ssid, bssid, signal, security, channel, frequency, in_use)`，已连接的排最前，其余按信号排序；同名 SSID 只留信号最强的一个 |
| `connect(ssid, password=None, hidden=False, priority=None, timeout=30)` | 连接并保存。已保存的网络可以不传密码；传了密码就更新保存的密码。新建的连接固定在 `wlan0`。密码错误抛 `AuthError`，并删掉这次新建的连接 |
| `disconnect()` | 断开当前网络。这个网络在重新连接或重启前不会自动重连，但可能转连其他已保存网络；要彻底断网用 `disable()` |
| `saved()` | 已保存网络 `SavedNetwork(ssid, name, uuid, priority, autoconnect, hidden)`，按优先级从高到低。热点连接和绑在其他网卡上的连接不列出 |
| `forget(ssid)` | 删除已保存网络 |
| `set_priority(ssid, n)` | 设置优先级，范围 -999 到 999 |
| `reorder([ssid, ...])` | 按列表顺序设置优先级（第一个最高），未列出的设为 0 |
| `set_autoconnect(ssid, bool)` | 允许或禁止自动连接 |
| `watch(callback)` | 后台线程监听 `nmcli device monitor wlan0`，状态变化时用新的 `Status` 回调；返回对象调用 `.stop()` 结束 |

### hotspot

| 函数 | 说明 |
|------|------|
| `status()` | 返回 `HotspotStatus(configured, active, ssid, password, security, channel, ip, clients)`。`clients` 来自 dnsmasq 租约，是未过期的 `Client(mac, ip, hostname)` |
| `configure(ssid=None, password=None, security=None, channel=None)` | 创建或修改 `Hotspot` 连接。未传的项沿用现有设置；从未配置过时，名称默认 `unihiker-` 加 `wlan0` MAC 后四位，密码随机 8 位数字。修改时会删掉旧连接再新建；热点正在运行时会用新设置重启 |
| `start(timeout=30)` | 启动热点，没配置过会先按默认值配置 |
| `stop()` | 停止热点，设置保留 |
| `is_active()` | 热点是否在运行 |

### 异常

都继承 `unihiker_m10_network.WifiError`：

| 异常 | 场景 |
|------|------|
| `NetworkManagerNotRunning` | 没有 `nmcli` 或 NetworkManager 没运行 |
| `AuthError` | 密码错误 |
| `NotFoundError` | SSID 或已保存网络不存在 |
| `ConnectionFailed` | 密码以外的原因导致连接失败 |
| `TimeoutError` | 超时（同时也是内置的 `TimeoutError`） |
| `InvalidArgumentError` | 参数不合法，例如 WPA 密码不是 8–63 位（同时也是 `ValueError`） |

GUI、Web 和用户程序可能同时操作网络。连接、删除、改优先级、配置热点这些多步操作用文件锁 `/run/unihiker-m10-network.lock` 串行执行。

## GUI 和 Web 的行为

**GUI（pyboardUI）**

- WiFi 开关调用 `wifi.enable()` / `wifi.disable()`，只开关 `wlan0`，热点不受影响。开关状态保存在 `config.cfg` 的 `wifi_enabled`，开机后按它恢复。
- 附近网络、已保存网络、当前连接、优先级编辑、忘记网络都直接对应上面的函数。
- 新连接的网络优先级设为现有最大值加 1，和以前写 `wpa_supplicant.conf` 时一样。
- 热点开关调用 `hotspot.configure()` + `hotspot.start()` / `hotspot.stop()`。
- 网络信息页的热点地址读的是 `p2p0` 的 IPv4，热点关闭后 NetworkManager 会移除这个地址。

**Web（pyboardWeb）**

`/wifi/status`、`/wifi/scan`、`/wifi/connect` 返回格式和前端匹配文字保持不变，内部改为调用 `unihiker_m10_network`。扫描结果过滤掉本机热点自己的 SSID。连接新网络时不再清掉其他已保存网络。

## 内核和软件包

内核配置（`device/rockchip/.chips/rk3308bs-unihiker/kernel/config`）里与网络相关的部分：

- netfilter、`nf_conntrack`、`nf_nat`、nftables（`nft_ct`、`nft_nat`、`nft_masq`、`nft_reject`）：热点共享上网的 NAT。没有这些时手机能连上热点、能拿到地址，但上不了网。
- USB 网卡：`usbnet` 及 RTL8152/8153、ASIX AX88772/AX88179、CDC ECM/NCM、RNDIS host、SR9700、CH9200、DM9601、SMSC95xx、LAN78xx，均为模块。

`upgrade.sh` 装的相关软件包：`network-manager`（基础系统已带）、`wpasupplicant`、`dnsmasq-base`（热点分地址）、`nftables`（NAT）、`iw`（排查用）、`isc-dhcp-server`、`bridge-utils`。

## 编译时做了什么

`rootfs/product/upgrade.sh` 在 chroot 里：

1. 取消对 NetworkManager 的屏蔽并启用，启用原版 `wpa_supplicant.service`。
2. 写 `10-unihiker.conf`，建 `system-connections/` 目录（权限 700）。
3. 写 `unihiker-nm-reload` 脚本、`.service`、`.path` 并启用。
4. 写并启用 `unihiker-m10-network-migrate.service`。
5. `isc-dhcp-server` 只配置 `br0`。
6. 用 `unihiker_m10_network/build_wheel.py` 打出 wheel（只用标准库，离线可用），装进 Python 3.11 和 3.12。

`unihiker_m10_network` 的单元测试在宿主机上就能跑，用录好的 `nmcli` 输出模拟，不需要板子：

```bash
cd rootfs/product/resource/unihiker_m10_network
python3 -B -m unittest discover -s tests
```

## 排查

```bash
nmcli dev                                             # wlan0、p2p0 是否 connected
journalctl -b -u NetworkManager --no-pager | tail -50
nmcli -f GENERAL.STATE,GENERAL.AUTOCONNECT,GENERAL.CONNECTION dev show wlan0
ps -ef | grep [w]pa_supplicant                        # 应只有一个 -u -s -O /run/wpa_supplicant 进程
cat /var/lib/NetworkManager/dnsmasq-p2p0.leases       # 热点分出去的地址
nft list ruleset | grep -i masq                       # 热点 NAT 规则
journalctl -u isc-dhcp-server --no-pager | tail       # USB 连电脑那一路
iw dev                                                # wlan0、p2p0 的信道
```

常见情况：

| 现象 | 原因 |
|------|------|
| `wlan0` 显示 `unavailable` | 有另一个 `wpa_supplicant` 进程绑着 `wlan0`（例如旧脚本手动起的），NetworkManager 接管不了 |
| 热点起不来，日志里 `Could not find "dnsmasq" binary` | 缺 `dnsmasq-base` |
| 手机连上热点但上不了网，`nft list ruleset` 没有 masquerade | 内核没开 netfilter/nftables NAT |
| 手改的连接文件不生效 | 文件不是 root 所有、权限 600；`unihiker-nm-reload.path` 会自动修正，也可以手动 `nmcli connection reload` |
| `wlan0` 显示 `connected (externally)` | 连接不是 NetworkManager 建立的，是别的程序自己调的 `wpa_supplicant`/`dhclient` |

## 待板上确认

以下几点按设计实现，还没有在板上逐项验证：

- 不写 `ifname` 执行 `nmcli dev wifi connect` 时，`[device-p2p0] allowed-connections` 能否阻止客户端连接落到 `p2p0`。
- `wifi.disable()` 后 `GENERAL.AUTOCONNECT` 是否为 `no`，且热点不断。
- 路由器不在第 6 信道时，热点能否同时工作。单芯片同时做客户端和热点一般要求两者在同一信道，可用 `iw dev` 查看两个接口的信道。
- 新镜像上手机经热点上网（NAT）。上一版测试时内核还没开 netfilter。
- GUI 默认的热点加密是 WPA/TKIP（沿用旧版），部分手机拒绝只用 TKIP 的热点，必要时在热点菜单切到 WPA2。
