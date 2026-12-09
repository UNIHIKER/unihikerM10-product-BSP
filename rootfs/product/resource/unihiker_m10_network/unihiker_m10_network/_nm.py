"""Thin wrapper around nmcli: run commands, parse terse output, map errors."""

import contextlib
import fcntl
import os
import shutil
import subprocess

from .exceptions import (
    AuthError,
    ConnectionFailed,
    InvalidArgumentError,
    NetworkManagerNotRunning,
    NotFoundError,
    TimeoutError,
    WifiError,
)

NMCLI = "nmcli"
WIFI_IFACE = "wlan0"
AP_IFACE = "p2p0"
HOTSPOT_ID = "Hotspot"
WIFI_TYPE = "802-11-wireless"

_LOCK_PATHS = ("/run/unihiker-m10-network.lock", "/tmp/unihiker-m10-network.lock")

# nmcli exit codes, see nmcli(1) "EXIT STATUS".
_EXIT_INVALID = 2
_EXIT_TIMEOUT = 3
_EXIT_ACTIVATION = 4
_EXIT_NOT_RUNNING = 8
_EXIT_NOT_FOUND = 10

# C.UTF-8 keeps messages in English for matching, and keeps SSIDs as UTF-8.
# Plain C would make nmcli escape every non-ASCII SSID.
_ENV_OVERRIDES = {"LANG": "C.UTF-8", "LC_ALL": "C.UTF-8", "LANGUAGE": ""}


def nmcli_available():
    return shutil.which(NMCLI) is not None


def run(args, *, timeout=30, check=True, secrets=False):
    """Run nmcli with terse, escaped output and return stdout."""
    if not nmcli_available():
        raise NetworkManagerNotRunning("nmcli is not installed")
    cmd = [NMCLI, "-t", "-e", "yes"]
    if secrets:
        cmd.append("-s")
    cmd += list(args)
    env = dict(os.environ, **_ENV_OVERRIDES)
    try:
        proc = subprocess.run(
            cmd,
            capture_output=True,
            encoding="utf-8",
            errors="replace",
            timeout=timeout,
            env=env,
        )
    except subprocess.TimeoutExpired as e:
        raise TimeoutError(f"nmcli did not finish in {timeout}s: {' '.join(args)}") from e
    if check and proc.returncode != 0:
        raise error_from(proc.returncode, (proc.stderr or proc.stdout).strip())
    return proc.stdout


def error_from(code, message):
    lower = message.lower()
    if code == _EXIT_NOT_RUNNING or "networkmanager is not running" in lower:
        return NetworkManagerNotRunning(message)
    if code == _EXIT_NOT_FOUND or "no network with ssid" in lower:
        return NotFoundError(message)
    if code == _EXIT_TIMEOUT:
        return TimeoutError(message)
    if "secrets were required" in lower or "no-secrets" in lower:
        return AuthError(message)
    if code == _EXIT_ACTIVATION:
        return ConnectionFailed(message)
    if code == _EXIT_INVALID:
        return InvalidArgumentError(message)
    return WifiError(message)


def split_terse(line):
    """Split one line of `nmcli -t -e yes` output into fields.

    Unescapes ``\\``, ``\\:`` and octal ``\\NNN``. Octal escapes are raw UTF-8
    bytes (what nmcli emits under a C locale for Chinese SSIDs).
    """
    fields = []
    buf = bytearray()
    i = 0
    while i < len(line):
        ch = line[i]
        if ch == "\\" and i + 1 < len(line):
            nxt = line[i + 1]
            if nxt in "01234567":
                j = i + 1
                while j < len(line) and j < i + 4 and line[j] in "01234567":
                    j += 1
                buf.append(int(line[i + 1:j], 8))
                i = j
                continue
            buf.extend(nxt.encode("utf-8"))
            i += 2
            continue
        if ch == ":":
            fields.append(buf.decode("utf-8", errors="replace"))
            buf = bytearray()
        else:
            buf.extend(ch.encode("utf-8"))
        i += 1
    fields.append(buf.decode("utf-8", errors="replace"))
    return fields


def parse_rows(text, nfields):
    """Parse tabular terse output. Rows with a different field count are skipped."""
    rows = []
    for line in text.splitlines():
        if not line:
            continue
        fields = split_terse(line)
        if len(fields) == nfields:
            rows.append(fields)
    return rows


def parse_props(text):
    """Parse multiline terse output (`con show <id>`, `dev show`) into a dict.

    Repeated keys such as IP4.ADDRESS[1], IP4.ADDRESS[2] are kept as is.
    """
    props = {}
    for line in text.splitlines():
        if ":" not in line:
            continue
        key, _, value = line.partition(":")
        props[key] = "".join(split_terse(value)) if "\\" in value else value
    return props


def to_int(value, default=0):
    try:
        return int(str(value).split()[0])
    except (ValueError, IndexError):
        return default


@contextlib.contextmanager
def lock():
    """Serialize multi-step changes across processes (GUI, web, user scripts)."""
    fd = None
    for path in _LOCK_PATHS:
        try:
            fd = os.open(path, os.O_RDWR | os.O_CREAT, 0o666)
            break
        except OSError:
            continue
    if fd is None:
        yield
        return
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        yield
    finally:
        fcntl.flock(fd, fcntl.LOCK_UN)
        os.close(fd)


def wifi_connections():
    """Return (name, uuid) of every Wi-Fi connection profile."""
    out = run(["-f", "NAME,UUID,TYPE", "connection", "show"])
    return [(name, uuid) for name, uuid, typ in parse_rows(out, 3) if typ == WIFI_TYPE]


def connection_props(uuid, fields, *, secrets=False):
    out = run(["-f", ",".join(fields), "connection", "show", "uuid", uuid], secrets=secrets)
    return parse_props(out)


def active_connection_uuids():
    out = run(["-f", "UUID,DEVICE", "connection", "show", "--active"])
    return {uuid: dev for uuid, dev in parse_rows(out, 2)}
