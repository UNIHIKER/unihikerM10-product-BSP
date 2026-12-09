"""Wi-Fi hotspot on p2p0, backed by NetworkManager (nmcli).

The hotspot runs on p2p0 while wlan0 stays connected to a router.
NetworkManager hands out 192.168.123.x addresses (dnsmasq) and NATs
clients to whatever uplink the board has.

Example::

    from unihiker_m10_network import hotspot

    hotspot.configure(ssid="MyUnihiker", password="12345678")
    hotspot.start()
    print(hotspot.status())
"""

import random
import time
from dataclasses import dataclass, field
from typing import List, Optional

from . import _nm
from .exceptions import InvalidArgumentError

__all__ = [
    "Client",
    "HotspotStatus",
    "SECURITY_MODES",
    "configure",
    "is_active",
    "start",
    "status",
    "stop",
]

ADDRESS = "192.168.123.1/24"
DEFAULT_CHANNEL = 6
LEASES_FILE = f"/var/lib/NetworkManager/dnsmasq-{_nm.AP_IFACE}.leases"

# security name -> (proto, pairwise, group)
SECURITY_MODES = {
    "wpa2": ("rsn", "ccmp", "ccmp"),
    "wpa-wpa2": ("wpa,rsn", "tkip,ccmp", "tkip"),
    "wpa": ("wpa", "tkip", "tkip"),
    "open": None,
}


@dataclass
class Client:
    mac: str
    ip: str
    hostname: str


@dataclass
class HotspotStatus:
    configured: bool
    active: bool
    ssid: Optional[str] = None
    password: Optional[str] = None
    security: Optional[str] = None
    channel: Optional[int] = None
    ip: Optional[str] = None
    clients: List[Client] = field(default_factory=list)


def _find_uuid():
    for name, uuid in _nm.wifi_connections():
        if name == _nm.HOTSPOT_ID:
            return uuid
    return None


def _security_name(proto):
    if not proto or proto == "--":
        return None
    for name, mode in SECURITY_MODES.items():
        if mode and mode[0] == proto:
            return name
    return proto


def _read_clients():
    clients = []
    now = time.time()
    try:
        with open(LEASES_FILE, encoding="utf-8", errors="replace") as f:
            for line in f:
                parts = line.split()
                if len(parts) < 4:
                    continue
                expiry, mac, ip, host = parts[:4]
                if expiry != "0" and _nm.to_int(expiry) < now:
                    continue
                clients.append(Client(mac=mac, ip=ip, hostname="" if host == "*" else host))
    except OSError:
        pass
    return clients


def status() -> HotspotStatus:
    """Return hotspot settings and whether it is running."""
    uuid = _find_uuid()
    if uuid is None:
        return HotspotStatus(configured=False, active=False)
    props = _nm.connection_props(
        uuid,
        [
            "802-11-wireless.ssid",
            "802-11-wireless.channel",
            "802-11-wireless-security.proto",
            "802-11-wireless-security.key-mgmt",
            "802-11-wireless-security.psk",
            "ipv4.addresses",
        ],
        secrets=True,
    )
    active = uuid in _nm.active_connection_uuids()
    key_mgmt = props.get("802-11-wireless-security.key-mgmt", "")
    security = "open" if key_mgmt in ("", "--", "none") else _security_name(
        props.get("802-11-wireless-security.proto", ""))
    if security is None:
        security = "wpa-wpa2"
    psk = props.get("802-11-wireless-security.psk", "")
    ip = props.get("ipv4.addresses", "").split("/")[0] or None
    return HotspotStatus(
        configured=True,
        active=active,
        ssid=props.get("802-11-wireless.ssid") or None,
        password=psk if psk and psk != "--" else None,
        security=security,
        channel=_nm.to_int(props.get("802-11-wireless.channel", "0")) or None,
        ip=ip,
        clients=_read_clients() if active else [],
    )


def _default_ssid():
    try:
        with open(f"/sys/class/net/{_nm.WIFI_IFACE}/address") as f:
            mac = f.read().strip().replace(":", "")
        return "unihiker-" + mac[-4:].upper()
    except OSError:
        return "unihiker-" + str(random.randint(1000, 9999))


def configure(ssid: Optional[str] = None, password: Optional[str] = None, *,
              security: Optional[str] = None, channel: Optional[int] = None) -> HotspotStatus:
    """Create or change the hotspot. Unspecified values keep their current setting.

    ``security`` is one of "wpa2" (default), "wpa-wpa2", "wpa", "open".
    If the hotspot is running it is restarted with the new settings.
    """
    if security is not None and security not in SECURITY_MODES:
        raise InvalidArgumentError(f"security must be one of {sorted(SECURITY_MODES)}")
    if password is not None and not 8 <= len(password) <= 63:
        raise InvalidArgumentError("hotspot password must be 8-63 characters")
    if channel is not None and not (isinstance(channel, int) and 1 <= channel <= 13):
        raise InvalidArgumentError("channel must be 1-13")

    with _nm.lock():
        cur = status()
        ssid = ssid or cur.ssid or _default_ssid()
        security = security or cur.security or "wpa2"
        channel = channel or cur.channel or DEFAULT_CHANNEL
        if security != "open":
            password = password or cur.password or str(random.randint(10000000, 99999999))

        # Recreate rather than modify: switching to/from "open" needs the
        # security setting removed, and a fresh profile is simplest.
        uuid = _find_uuid()
        if uuid:
            _nm.run(["connection", "delete", "uuid", uuid])
        args = [
            "connection", "add", "type", "wifi",
            "ifname", _nm.AP_IFACE, "con-name", _nm.HOTSPOT_ID,
            "autoconnect", "no", "ssid", ssid,
            "802-11-wireless.mode", "ap",
            "802-11-wireless.band", "bg",
            "802-11-wireless.channel", str(channel),
            "ipv4.method", "shared",
            "ipv4.addresses", ADDRESS,
            "ipv6.method", "disabled",
        ]
        mode = SECURITY_MODES[security]
        if mode:
            proto, pairwise, group = mode
            args += [
                "802-11-wireless-security.key-mgmt", "wpa-psk",
                "802-11-wireless-security.psk", password,
                "802-11-wireless-security.proto", proto,
                "802-11-wireless-security.pairwise", pairwise,
                "802-11-wireless-security.group", group,
            ]
        _nm.run(args)
        if cur.active:
            _nm.run(["--wait", "30", "connection", "up", "id", _nm.HOTSPOT_ID], timeout=35)
    return status()


def start(timeout: int = 30) -> HotspotStatus:
    """Start the hotspot, creating a default one first if needed."""
    if not status().configured:
        configure()
    with _nm.lock():
        _nm.run(["--wait", str(timeout), "connection", "up", "id", _nm.HOTSPOT_ID],
                timeout=timeout + 5)
    return status()


def stop() -> None:
    """Stop the hotspot. Settings are kept."""
    with _nm.lock():
        uuid = _find_uuid()
        if uuid and uuid in _nm.active_connection_uuids():
            _nm.run(["connection", "down", "uuid", uuid])


def is_active() -> bool:
    """Return True if the hotspot is running."""
    uuid = _find_uuid()
    return bool(uuid) and uuid in _nm.active_connection_uuids()
