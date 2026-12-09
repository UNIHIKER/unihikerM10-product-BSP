"""Wi-Fi and hotspot control for UNIHIKER M10.

All operations go through NetworkManager (nmcli), so changes made here,
with nmcli/nmtui, or by editing /etc/NetworkManager/system-connections
are the same thing.

    from unihiker_m10_network import wifi, hotspot
"""

from . import hotspot, wifi
from .exceptions import (
    AuthError,
    ConnectionFailed,
    InvalidArgumentError,
    NetworkManagerNotRunning,
    NotFoundError,
    TimeoutError,
    WifiError,
)

__version__ = "0.1.1"

__all__ = [
    "AuthError",
    "ConnectionFailed",
    "InvalidArgumentError",
    "NetworkManagerNotRunning",
    "NotFoundError",
    "TimeoutError",
    "WifiError",
    "hotspot",
    "wifi",
]
