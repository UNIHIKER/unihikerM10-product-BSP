"""Exceptions raised by unihiker_m10_network."""

import builtins


class WifiError(Exception):
    """Base class for every error raised by this package."""


class NetworkManagerNotRunning(WifiError):
    """nmcli is missing or NetworkManager is not running."""


class NotFoundError(WifiError):
    """The SSID, saved network or device does not exist."""


class AuthError(WifiError):
    """The access point rejected the password."""


class ConnectionFailed(WifiError):
    """Activation failed for a reason other than a wrong password."""


class InvalidArgumentError(WifiError, ValueError):
    """An argument was rejected before or by nmcli."""


class TimeoutError(WifiError, builtins.TimeoutError):
    """The operation did not finish in time."""
