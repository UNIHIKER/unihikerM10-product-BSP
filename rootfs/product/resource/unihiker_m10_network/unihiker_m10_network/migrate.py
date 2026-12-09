"""Import networks from wpa_supplicant.conf into NetworkManager keyfiles.

Runs at boot before NetworkManager starts (unihiker-m10-network-migrate.service),
so it writes keyfiles directly instead of calling nmcli. Afterwards the old
file is renamed to wpa_supplicant.conf.migrated so the service does not run again.

    python3 -m unihiker_m10_network.migrate [--conf PATH] [--dest DIR] [--keep]
"""

import argparse
import os
import re
import sys
import uuid as uuidlib

WPA_CONF = "/etc/wpa_supplicant/wpa_supplicant.conf"
KEYFILE_DIR = "/etc/NetworkManager/system-connections"
IFACE = "wlan0"


def _unquote(value):
    value = value.strip()
    if len(value) >= 2 and value[0] == value[-1] == '"':
        return value[1:-1], True
    return value, False


def parse_wpa_conf(text):
    """Return a list of dicts, one per network={...} block."""
    networks = []
    for block in re.findall(r"network\s*=\s*\{(.*?)\}", text, re.S):
        net = {}
        for line in block.splitlines():
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, _, value = line.partition("=")
            net[key.strip()] = value.strip()
        networks.append(net)
    return networks


def _decode_ssid(raw):
    value, quoted = _unquote(raw)
    if quoted:
        return value.encode("utf-8")
    try:
        return bytes.fromhex(value)
    except ValueError:
        return value.encode("utf-8")


def _keyfile_escape(value):
    value = value.replace("\\", "\\\\").replace("\n", "\\n").replace("\t", "\\t")
    if value.startswith(" "):
        value = "\\s" + value[1:]
    return value


def _keyfile_ssid(ssid_bytes):
    try:
        text = ssid_bytes.decode("utf-8")
    except UnicodeDecodeError:
        text = None
    if text is not None and text.isprintable() and ";" not in text and text == text.strip():
        return _keyfile_escape(text)
    return ";".join(str(b) for b in ssid_bytes) + ";"


def to_keyfile(net):
    """Build keyfile text for one parsed network, or None if unsupported."""
    if "ssid" not in net or net.get("disabled") == "1":
        return None
    key_mgmt = net.get("key_mgmt", "WPA-PSK").upper()
    if "psk" in net:
        psk, quoted = _unquote(net["psk"])
        if not quoted and not re.fullmatch(r"[0-9a-fA-F]{64}", psk):
            return None
    elif key_mgmt == "NONE" and not any(k.startswith("wep_key") for k in net):
        psk = None
    else:
        return None

    ssid_bytes = _decode_ssid(net["ssid"])
    name = ssid_bytes.decode("utf-8", errors="replace")
    lines = [
        "[connection]",
        f"id={_keyfile_escape(name)}",
        f"uuid={uuidlib.uuid4()}",
        "type=wifi",
        f"interface-name={IFACE}",
    ]
    prio = net.get("priority")
    if prio and re.fullmatch(r"-?\d+", prio):
        lines.append(f"autoconnect-priority={max(-999, min(999, int(prio)))}")
    lines += ["", "[wifi]", "mode=infrastructure", f"ssid={_keyfile_ssid(ssid_bytes)}"]
    if net.get("scan_ssid") == "1":
        lines.append("hidden=true")
    if psk is not None:
        lines += ["", "[wifi-security]", "key-mgmt=wpa-psk", f"psk={_keyfile_escape(psk)}"]
    lines += ["", "[ipv4]", "method=auto", "", "[ipv6]", "addr-gen-mode=default", "method=auto", ""]
    return name, ssid_bytes, "\n".join(lines)


def _existing_ssids(dest):
    found = set()
    try:
        names = os.listdir(dest)
    except OSError:
        return found
    for fname in names:
        try:
            with open(os.path.join(dest, fname), encoding="utf-8", errors="replace") as f:
                for line in f:
                    if line.startswith("ssid="):
                        found.add(line[5:].rstrip("\n"))
        except OSError:
            continue
    return found


def _file_name(name, dest):
    base = re.sub(r"[^A-Za-z0-9_.-]", "_", name).strip("._") or "wifi"
    path = os.path.join(dest, base + ".nmconnection")
    n = 1
    while os.path.exists(path):
        n += 1
        path = os.path.join(dest, f"{base}-{n}.nmconnection")
    return path


def migrate(conf=WPA_CONF, dest=KEYFILE_DIR, keep=False):
    """Convert networks in ``conf`` into keyfiles in ``dest``. Returns imported names."""
    with open(conf, encoding="utf-8", errors="replace") as f:
        text = f.read()
    os.makedirs(dest, mode=0o700, exist_ok=True)
    existing = _existing_ssids(dest)
    imported = []
    for net in parse_wpa_conf(text):
        built = to_keyfile(net)
        if built is None:
            continue
        name, ssid_bytes, content = built
        if _keyfile_ssid(ssid_bytes) in existing:
            continue
        path = _file_name(name, dest)
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(content)
        existing.add(_keyfile_ssid(ssid_bytes))
        imported.append(name)
    if not keep:
        os.replace(conf, conf + ".migrated")
    return imported


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--conf", default=WPA_CONF)
    parser.add_argument("--dest", default=KEYFILE_DIR)
    parser.add_argument("--keep", action="store_true", help="do not rename the old file")
    args = parser.parse_args(argv)
    if not os.path.exists(args.conf):
        return 0
    names = migrate(args.conf, args.dest, args.keep)
    for name in names:
        print(f"imported {name}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
