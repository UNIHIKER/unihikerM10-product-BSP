"""Wi-Fi client on wlan0, backed by NetworkManager (nmcli).

Example::

    from unihiker_m10_network import wifi

    for ap in wifi.scan():
        print(ap.ssid, ap.signal, ap.security)
    wifi.connect("Home", "12345678")
    print(wifi.status())
"""

import os
import subprocess
import threading
from dataclasses import dataclass
from typing import Callable, List, Optional

from . import _nm
from .exceptions import InvalidArgumentError, NetworkManagerNotRunning, NotFoundError, WifiError

__all__ = [
    "AccessPoint",
    "SavedNetwork",
    "Status",
    "Watcher",
    "connect",
    "disable",
    "disconnect",
    "enable",
    "forget",
    "is_enabled",
    "reorder",
    "saved",
    "scan",
    "set_autoconnect",
    "set_priority",
    "status",
    "watch",
]

PRIORITY_MIN = -999
PRIORITY_MAX = 999


@dataclass
class AccessPoint:
    ssid: str
    bssid: str
    signal: int
    security: str
    channel: int
    frequency: int
    in_use: bool

    @property
    def secured(self) -> bool:
        return bool(self.security)


@dataclass
class SavedNetwork:
    ssid: str
    name: str
    uuid: str
    priority: int
    autoconnect: bool
    hidden: bool


@dataclass
class Status:
    enabled: bool
    state: str
    ssid: Optional[str] = None
    signal: Optional[int] = None
    ip: Optional[str] = None
    connection: Optional[str] = None

    @property
    def connected(self) -> bool:
        return self.state == "connected"


# NMDeviceState numeric values -> simplified state names
def _state_name(code):
    if 100 <= code < 110:
        return "connected"
    if 40 <= code < 100:
        return "connecting"
    if code == 110:
        return "disconnecting"
    if code == 30 or code == 120:
        return "disconnected"
    if code == 20:
        return "unavailable"
    if code == 10:
        return "unmanaged"
    return "unknown"


def _device_props():
    return _nm.parse_props(_nm.run([
        "-f", "GENERAL.STATE,GENERAL.AUTOCONNECT,GENERAL.CONNECTION,GENERAL.CON-UUID,IP4.ADDRESS",
        "device", "show", _nm.WIFI_IFACE,
    ]))


def _radio_on():
    return _nm.run(["radio", "wifi"]).strip() == "enabled"


def is_enabled() -> bool:
    """Return True if the radio is on and wlan0 is allowed to connect."""
    if not _radio_on():
        return False
    return _device_props().get("GENERAL.AUTOCONNECT", "yes") == "yes"


def enable() -> None:
    """Turn Wi-Fi on and join the highest-priority saved network in range.

    Bare ``nmcli device connect`` right after radio-on often races an incomplete
    scan: only the nearest AP is visible yet, so that profile wins even when
    another saved network has a higher autoconnect-priority. Once connected,
    NetworkManager will not replace the active profile. Scan first, then
    activate by priority.
    """
    _nm.run(["radio", "wifi", "on"])
    _nm.run(["device", "set", _nm.WIFI_IFACE, "autoconnect", "yes"])
    try:
        aps = scan(rescan=True)
        visible = {ap.ssid for ap in aps if ap.ssid}
        for net in saved():
            if not net.autoconnect:
                continue
            if net.ssid not in visible:
                continue
            _nm.run(["--wait", "30", "connection", "up", "uuid", net.uuid,
                     "ifname", _nm.WIFI_IFACE], check=False)
            return
    except WifiError:
        pass
    _nm.run(["--wait", "0", "device", "connect", _nm.WIFI_IFACE], check=False)


def disable(*, radio: bool = False) -> None:
    """Turn Wi-Fi off.

    By default only wlan0 is disconnected and kept from reconnecting; the
    hotspot on p2p0 keeps running. With ``radio=True`` the whole radio is
    switched off, which also stops the hotspot.
    """
    if radio:
        _nm.run(["radio", "wifi", "off"])
        return
    _nm.run(["device", "set", _nm.WIFI_IFACE, "autoconnect", "no"])
    _nm.run(["device", "disconnect", _nm.WIFI_IFACE], check=False)


def status() -> Status:
    """Return the current state of wlan0.

    SSID comes from the active connection profile (one ``nmcli`` call), not from
    a Wi-Fi rescan — submenu entry must stay snappy on the UI thread.
    """
    radio_on = _radio_on()
    props = _device_props()
    enabled = radio_on and props.get("GENERAL.AUTOCONNECT", "yes") == "yes"
    state = _state_name(_nm.to_int(props.get("GENERAL.STATE", "0")))
    if not enabled and state not in ("connected", "connecting"):
        state = "disabled"
    connection = props.get("GENERAL.CONNECTION") or None
    if connection == "--":
        connection = None
    ip = None
    for key, value in props.items():
        if key.startswith("IP4.ADDRESS") and value:
            ip = value.split("/")[0]
            break
    ssid = signal = None
    if state == "connected":
        uuid = props.get("GENERAL.CON-UUID", "")
        if uuid and uuid != "--":
            cprops = _nm.connection_props(uuid, ["802-11-wireless.ssid"])
            ssid = cprops.get("802-11-wireless.ssid") or None
        if not ssid:
            ssid = connection
    return Status(enabled=enabled, state=state, ssid=ssid, signal=signal, ip=ip, connection=connection)


def scan(rescan: bool = True, *, dedupe: bool = True, include_hidden: bool = False,
         timeout: int = 30) -> List[AccessPoint]:
    """Scan for access points on wlan0.

    With ``dedupe`` only the strongest BSSID of each SSID is kept.
    Results are sorted with the connected network first, then by signal.
    """
    out = _nm.run(
        [
            "-f", "IN-USE,BSSID,SSID,CHAN,FREQ,SIGNAL,SECURITY",
            "device", "wifi", "list", "ifname", _nm.WIFI_IFACE,
            "--rescan", "yes" if rescan else "no",
        ],
        timeout=timeout,
    )
    aps = []
    for in_use, bssid, ssid, chan, freq, signal, security in _nm.parse_rows(out, 7):
        if not ssid and not include_hidden:
            continue
        security = "" if security in ("", "--") else security
        aps.append(AccessPoint(
            ssid=ssid,
            bssid=bssid,
            signal=_nm.to_int(signal),
            security=security,
            channel=_nm.to_int(chan),
            frequency=_nm.to_int(freq),
            in_use=in_use.strip() == "*",
        ))
    if dedupe:
        best = {}
        for ap in aps:
            cur = best.get(ap.ssid)
            if cur is None or ap.in_use or (not cur.in_use and ap.signal > cur.signal):
                best[ap.ssid] = ap
        aps = list(best.values())
    aps.sort(key=lambda a: (not a.in_use, -a.signal, a.ssid))
    return aps


def _client_networks():
    """Saved Wi-Fi client profiles usable on wlan0 (hotspot profiles excluded).

    ``nmcli -f ... connection show`` (list mode) only allows a fixed set of
    columns (NAME/UUID/TYPE/AUTOCONNECT/...). Detailed Wi-Fi properties like
    ``802-11-wireless.ssid`` must be queried per UUID; asking for them in list
    mode raises InvalidArgumentError on current NetworkManager.
    """
    # List-safe columns only (see nmcli error: "allowed fields: NAME,UUID,...")
    list_fields = [
        "NAME",
        "UUID",
        "TYPE",
        "AUTOCONNECT",
        "AUTOCONNECT-PRIORITY",
    ]
    out = _nm.run(["-f", ",".join(list_fields), "connection", "show"])
    detail_fields = [
        "802-11-wireless.ssid",
        "802-11-wireless.mode",
        "802-11-wireless.hidden",
        "connection.interface-name",
    ]
    nets = []
    for name, uuid, typ, autoconnect, priority in _nm.parse_rows(out, len(list_fields)):
        if typ != _nm.WIFI_TYPE:
            continue
        props = _nm.connection_props(uuid, detail_fields)
        mode = props.get("802-11-wireless.mode", "")
        iface = props.get("connection.interface-name", "") or ""
        if mode == "ap" or iface not in ("", "--", _nm.WIFI_IFACE):
            continue
        ssid = props.get("802-11-wireless.ssid") or name
        nets.append(SavedNetwork(
            ssid=ssid,
            name=name,
            uuid=uuid,
            priority=_nm.to_int(priority),
            autoconnect=autoconnect != "no",
            hidden=props.get("802-11-wireless.hidden") == "yes",
        ))
    return nets


def saved() -> List[SavedNetwork]:
    """Return saved networks, highest priority first."""
    nets = _client_networks()
    nets.sort(key=lambda n: (-n.priority, n.ssid))
    return nets


def _find(ssid):
    return [n for n in _client_networks() if n.ssid == ssid]


def _require(ssid):
    nets = _find(ssid)
    if not nets:
        raise NotFoundError(f"no saved network with SSID {ssid!r}")
    return nets


def _check_priority(priority):
    if not isinstance(priority, int) or not PRIORITY_MIN <= priority <= PRIORITY_MAX:
        raise InvalidArgumentError(f"priority must be an int in [{PRIORITY_MIN}, {PRIORITY_MAX}]")


def _check_password(password):
    if password is not None and not (8 <= len(password) <= 63 or len(password) == 64):
        raise InvalidArgumentError("WPA password must be 8-63 characters (or 64 hex digits)")


def connect(ssid: str, password: Optional[str] = None, *, hidden: bool = False,
            priority: Optional[int] = None, timeout: int = 30,
            bssid: Optional[str] = None) -> Status:
    """Connect wlan0 to ``ssid`` and save it.

    If the network is already saved and ``password`` is None, the saved
    password is used. A wrong password raises AuthError and a newly created
    profile is removed again, like a phone does.

    For new networks, ``bssid`` (when known from scan) is preferred as the
    nmcli connect target so Chinese / non-ASCII SSIDs still match the AP.
    The saved profile name remains ``ssid``.
    """
    if not ssid:
        raise InvalidArgumentError("ssid must not be empty")
    _check_password(password)
    if priority is not None:
        _check_priority(priority)

    with _nm.lock():
        existing = _find(ssid)
        if existing:
            uuid = existing[0].uuid
            if password is not None:
                _nm.run(["connection", "modify", "uuid", uuid,
                         "802-11-wireless-security.key-mgmt", "wpa-psk",
                         "802-11-wireless-security.psk", password])
            _nm.run(["--wait", str(timeout), "connection", "up", "uuid", uuid,
                     "ifname", _nm.WIFI_IFACE], timeout=timeout + 5)
        else:
            # Prefer BSSID so non-ASCII SSIDs still match the scanned AP.
            targets = []
            if bssid:
                targets.append(bssid)
            if ssid not in targets:
                targets.append(ssid)
            last_error = None
            connected = False
            for target in targets:
                args = ["--wait", str(timeout), "device", "wifi", "connect", target]
                if password is not None:
                    args += ["password", password]
                args += ["ifname", _nm.WIFI_IFACE, "name", ssid]
                if hidden:
                    args += ["hidden", "yes"]
                try:
                    _nm.run(args, timeout=timeout + 5)
                    connected = True
                    break
                except NotFoundError as e:
                    last_error = e
                    continue
                except WifiError:
                    for net in _find(ssid):
                        _nm.run(["connection", "delete", "uuid", net.uuid], check=False)
                    raise
            if not connected:
                for net in _find(ssid):
                    _nm.run(["connection", "delete", "uuid", net.uuid], check=False)
                raise last_error or NotFoundError(f"no network with SSID {ssid!r}")
            existing = _find(ssid)
            uuid = existing[0].uuid if existing else None
            if uuid:
                _nm.run(["connection", "modify", "uuid", uuid,
                         "connection.interface-name", _nm.WIFI_IFACE])
        if priority is not None and uuid:
            _nm.run(["connection", "modify", "uuid", uuid,
                     "connection.autoconnect-priority", str(priority)])
    return status()


def disconnect() -> None:
    """Leave the current network.

    That network is not rejoined automatically until connect() or reboot.
    Other saved networks may still be joined; use disable() to stay offline.
    """
    uuid = _device_props().get("GENERAL.CON-UUID", "")
    if uuid and uuid != "--":
        _nm.run(["connection", "down", "uuid", uuid])


def forget(ssid: str) -> None:
    """Delete the saved network ``ssid``."""
    with _nm.lock():
        for net in _require(ssid):
            _nm.run(["connection", "delete", "uuid", net.uuid])


def set_priority(ssid: str, priority: int) -> None:
    """Set the autoconnect priority of ``ssid``. Higher wins (-999..999)."""
    _check_priority(priority)
    with _nm.lock():
        for net in _require(ssid):
            _nm.run(["connection", "modify", "uuid", net.uuid,
                     "connection.autoconnect-priority", str(priority)])


def reorder(ssids: List[str]) -> None:
    """Give ``ssids`` descending priorities, first one highest.

    Saved networks that are not listed get priority 0.
    """
    with _nm.lock():
        nets = _client_networks()
        by_ssid = {}
        for net in nets:
            by_ssid.setdefault(net.ssid, []).append(net)
        for ssid in ssids:
            if ssid not in by_ssid:
                raise NotFoundError(f"no saved network with SSID {ssid!r}")
        wanted = {ssid: (len(ssids) - i) * 10 for i, ssid in enumerate(ssids)}
        for net in nets:
            prio = wanted.get(net.ssid, 0)
            if net.priority != prio:
                _nm.run(["connection", "modify", "uuid", net.uuid,
                         "connection.autoconnect-priority", str(prio)])


def set_autoconnect(ssid: str, enabled: bool) -> None:
    """Allow or forbid automatic connection to ``ssid``."""
    with _nm.lock():
        for net in _require(ssid):
            _nm.run(["connection", "modify", "uuid", net.uuid,
                     "connection.autoconnect", "yes" if enabled else "no"])


class Watcher:
    """Calls a function with a fresh Status whenever wlan0 changes state."""

    def __init__(self, callback: Callable[[Status], None]):
        self._callback = callback
        self._proc = subprocess.Popen(
            [_nm.NMCLI, "device", "monitor", _nm.WIFI_IFACE],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            encoding="utf-8",
            errors="replace",
            env=dict(os.environ, **_nm._ENV_OVERRIDES),
        )
        self._thread = threading.Thread(target=self._loop, daemon=True)
        self._thread.start()

    def _loop(self):
        for _line in self._proc.stdout:
            try:
                self._callback(status())
            except Exception:
                pass

    def stop(self) -> None:
        if self._proc.poll() is None:
            self._proc.terminate()
            try:
                self._proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                self._proc.kill()


def watch(callback: Callable[[Status], None]) -> Watcher:
    """Start watching wlan0. Call ``.stop()`` on the result to end it."""
    if not _nm.nmcli_available():
        raise NetworkManagerNotRunning("nmcli is not installed")
    return Watcher(callback)
