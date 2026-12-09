"""APT / pip mirror profiles for Unihiker system settings."""

from __future__ import annotations

import os
import socket
import subprocess
from typing import Dict, Optional, Tuple

MIRROR_IDS = ("official", "tuna", "aliyun")

APT_SOURCES: Dict[str, str] = {
    "official": """\
deb http://deb.debian.org/debian bookworm main contrib non-free non-free-firmware
deb http://deb.debian.org/debian bookworm-updates main contrib non-free non-free-firmware
deb http://security.debian.org/debian-security bookworm-security main contrib non-free non-free-firmware
""",
    "tuna": """\
deb https://mirrors.tuna.tsinghua.edu.cn/debian bookworm main contrib non-free non-free-firmware
deb https://mirrors.tuna.tsinghua.edu.cn/debian bookworm-updates main contrib non-free non-free-firmware
deb https://mirrors.tuna.tsinghua.edu.cn/debian-security bookworm-security main contrib non-free non-free-firmware
""",
    "aliyun": """\
deb https://mirrors.aliyun.com/debian bookworm main contrib non-free non-free-firmware
deb https://mirrors.aliyun.com/debian bookworm-updates main contrib non-free non-free-firmware
deb https://mirrors.aliyun.com/debian-security bookworm-security main contrib non-free non-free-firmware
""",
}

PIP_INDEX: Dict[str, Tuple[str, Optional[str]]] = {
    # (index-url, trusted-host or None)
    "official": ("https://pypi.org/simple", None),
    "tuna": ("https://pypi.tuna.tsinghua.edu.cn/simple", "pypi.tuna.tsinghua.edu.cn"),
    "aliyun": ("https://mirrors.aliyun.com/pypi/simple", "mirrors.aliyun.com"),
}


def normalize_id(value: Optional[str], fallback: str = "official") -> str:
    if value in MIRROR_IDS:
        return value
    return fallback


def default_mirror_for_language(language: Optional[str]) -> str:
    """zh-cn → aliyun; anything else → official."""
    lang = (language or "").lower()
    if "zh" in lang:
        return "aliyun"
    return "official"


def is_online(timeout: float = 1.5) -> bool:
    """True if a default route / basic connectivity looks available."""
    try:
        r = subprocess.run(
            ["ip", "-4", "route", "get", "1.1.1.1"],
            capture_output=True,
            timeout=timeout,
            check=False,
        )
        if r.returncode == 0 and r.stdout:
            return True
    except (OSError, subprocess.TimeoutExpired):
        pass
    try:
        socket.create_connection(("1.1.1.1", 53), timeout=timeout).close()
        return True
    except OSError:
        return False


def _sudo_write(path: str, content: str) -> None:
    subprocess.run(
        ["sudo", "tee", path],
        input=content.encode("utf-8"),
        stdout=subprocess.DEVNULL,
        check=True,
    )


def _pip_conf_text(mirror_id: str) -> str:
    index, trusted = PIP_INDEX[normalize_id(mirror_id)]
    lines = ["[global]", f"index-url = {index}", "proxy ="]
    if trusted:
        lines.append(f"trusted-host = {trusted}")
    return "\n".join(lines) + "\n"


def apt_update(*, timeout: int = 180) -> None:
    """Run apt-get update; failures are non-fatal for the caller."""
    subprocess.run(
        ["sudo", "apt-get", "update"],
        check=False,
        timeout=timeout,
    )


def set_apt_mirror(mirror_id: str, *, do_update: bool = True) -> None:
    """Write sources.list first; optional apt-get update afterwards.

    Callers that persist UI state should save config after this returns with
    do_update=False (or right after the write) so a long update cannot leave
    sources.list and config.cfg out of sync.
    """
    mirror_id = normalize_id(mirror_id)
    text = APT_SOURCES[mirror_id]
    _sudo_write("/etc/apt/sources.list", text)
    if do_update:
        apt_update()


def set_pip_mirror(mirror_id: str) -> None:
    mirror_id = normalize_id(mirror_id)
    conf = _pip_conf_text(mirror_id)
    for path in (
        "/etc/pip.conf",
        "/root/.pip/pip.conf",
        "/root/.config/pip/pip.conf",
    ):
        parent = os.path.dirname(path)
        subprocess.run(["sudo", "mkdir", "-p", parent], check=False)
        _sudo_write(path, conf)


def apply_mirrors(apt_id: str, pip_id: str, *, do_apt_update: bool = True) -> None:
    set_apt_mirror(apt_id, do_update=do_apt_update)
    set_pip_mirror(pip_id)


def detect_apt_mirror() -> str:
    try:
        with open("/etc/apt/sources.list", encoding="utf-8") as f:
            body = f.read()
    except OSError:
        return "official"
    if "aliyun.com" in body:
        return "aliyun"
    if "tuna.tsinghua" in body:
        return "tuna"
    return "official"


def detect_pip_mirror() -> str:
    for path in ("/etc/pip.conf", "/root/.config/pip/pip.conf", "/root/.pip/pip.conf"):
        try:
            with open(path, encoding="utf-8") as f:
                body = f.read()
        except OSError:
            continue
        if "aliyun.com" in body:
            return "aliyun"
        if "tuna.tsinghua" in body:
            return "tuna"
        if "pypi.org" in body:
            return "official"
    return "official"
