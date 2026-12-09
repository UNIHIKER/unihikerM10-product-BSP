import os
import subprocess
import sys
import tempfile
import unittest
import zipfile
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from unihiker_m10_network import _nm, hotspot, migrate, wifi  # noqa: E402
from unihiker_m10_network.exceptions import (  # noqa: E402
    AuthError,
    InvalidArgumentError,
    NetworkManagerNotRunning,
    NotFoundError,
)

SCAN = (
    "*:AA\\:BB\\:CC\\:00\\:00\\:01:Home:6:2437 MHz:80:WPA2\n"
    " :AA\\:BB\\:CC\\:00\\:00\\:02:Home:11:2462 MHz:90:WPA2\n"
    " :AA\\:BB\\:CC\\:00\\:00\\:03:咖啡店\\:5G:1:2412 MHz:40:\n"
    " :AA\\:BB\\:CC\\:00\\:00\\:04::1:2412 MHz:70:WPA2\n"
    " :AA\\:BB\\:CC\\:00\\:00\\:05:Office:1:2412 MHz:60:WPA1 WPA2\n"
)

CONNECTIONS = {
    "u-home": ("Home", {"802-11-wireless.ssid": "Home", "802-11-wireless.mode": "infrastructure",
                        "802-11-wireless.hidden": "no", "connection.interface-name": "wlan0",
                        "connection.autoconnect": "yes", "connection.autoconnect-priority": "10"}),
    "u-office": ("Office", {"802-11-wireless.ssid": "Office", "802-11-wireless.mode": "infrastructure",
                            "802-11-wireless.hidden": "no", "connection.interface-name": "",
                            "connection.autoconnect": "yes", "connection.autoconnect-priority": "20"}),
    "u-hot": ("Hotspot", {"802-11-wireless.ssid": "unihiker-AB12", "802-11-wireless.mode": "ap",
                          "802-11-wireless.hidden": "no", "connection.interface-name": "p2p0",
                          "connection.autoconnect": "no", "connection.autoconnect-priority": "0",
                          "802-11-wireless.channel": "6", "802-11-wireless-security.proto": "rsn",
                          "802-11-wireless-security.key-mgmt": "wpa-psk",
                          "802-11-wireless-security.psk": "12345678",
                          "ipv4.addresses": "192.168.123.1/24"}),
}


class FakeNM:
    """Answers nmcli calls from in-memory state and records every call."""

    def __init__(self):
        self.calls = []
        self.connections = {k: (n, dict(p)) for k, (n, p) in CONNECTIONS.items()}
        self.active = {"u-home": "wlan0"}
        self.radio = "enabled"
        self.connect_error = None
        self.device = {
            "GENERAL.STATE": "100 (connected)",
            "GENERAL.AUTOCONNECT": "yes",
            "GENERAL.CONNECTION": "Home",
            "GENERAL.CON-UUID": "u-home",
            "IP4.ADDRESS[1]": "192.168.0.134/24",
        }

    def __call__(self, cmd, **kwargs):
        args = cmd[1:]
        while args and args[0] in ("-t", "-e", "yes", "-s"):
            args = args[1:]
        fields = None
        if args and args[0] == "-f":
            fields, args = args[1].split(","), args[2:]
        if args and args[0] == "--wait":
            args = args[2:]
        self.calls.append(args)
        out, code = self.handle(args, fields)
        return subprocess.CompletedProcess(cmd, code, stdout=out if code == 0 else "",
                                           stderr="" if code == 0 else out)

    def handle(self, args, fields):
        if args == ["radio", "wifi"]:
            return self.radio + "\n", 0
        if args[:2] == ["radio", "wifi"]:
            self.radio = "enabled" if args[2] == "on" else "disabled"
            return "", 0
        if args[:3] == ["device", "show", "wlan0"]:
            wanted = [f.split("[")[0] for f in fields] if fields else None
            return "".join(f"{k}:{v}\n" for k, v in self.device.items()
                           if wanted is None or k.split("[")[0] in wanted), 0
        if args[:4] == ["device", "set", "wlan0", "autoconnect"]:
            self.device["GENERAL.AUTOCONNECT"] = args[4]
            return "", 0
        if args[:2] == ["device", "disconnect"]:
            self.device.update({"GENERAL.STATE": "30 (disconnected)", "GENERAL.CONNECTION": "",
                                "GENERAL.CON-UUID": ""})
            self.device.pop("IP4.ADDRESS[1]", None)
            return "", 0
        if args[:3] == ["device", "wifi", "list"]:
            return SCAN, 0
        if args[:2] == ["connection", "show"] and len(args) == 2:
            # Real nmcli list mode rejects detail fields like 802-11-wireless.ssid.
            allowed = {
                "NAME", "UUID", "TYPE", "TIMESTAMP", "TIMESTAMP-REAL",
                "AUTOCONNECT", "AUTOCONNECT-PRIORITY", "READONLY", "DBUS-PATH",
                "ACTIVE", "DEVICE", "STATE", "ACTIVE-PATH", "SLAVE", "FILENAME",
            }
            if fields and any(f not in allowed for f in fields):
                bad = next(f for f in fields if f not in allowed)
                return (f"Error: invalid field '{bad}'; allowed fields: "
                        + ",".join(sorted(allowed)) + ".\n", 2)
            rows = []
            for u, (n, p) in self.connections.items():
                vals = []
                for f in (fields or ["NAME", "UUID", "TYPE"]):
                    if f == "NAME":
                        vals.append(n)
                    elif f == "UUID":
                        vals.append(u)
                    elif f == "TYPE":
                        vals.append("802-11-wireless")
                    elif f == "AUTOCONNECT":
                        vals.append(str(p.get("connection.autoconnect", "yes")))
                    elif f == "AUTOCONNECT-PRIORITY":
                        vals.append(str(p.get("connection.autoconnect-priority", "0")))
                    else:
                        vals.append("")
                rows.append(":".join(vals))
            if fields and len(fields) >= 5:
                rows.append("lo:u-lo:loopback:yes:0")
            else:
                rows.append("lo:u-lo:loopback")
            return "\n".join(rows) + "\n", 0
        if args[:3] == ["connection", "show", "--active"]:
            return "".join(f"{u}:{d}\n" for u, d in self.active.items()), 0
        if args[:3] == ["connection", "show", "uuid"]:
            _, props = self.connections[args[3]]
            return "".join(f"{f}:{props.get(f, '')}\n" for f in fields), 0
        if args[:3] == ["device", "wifi", "connect"]:
            target = args[3]
            name = args[args.index("name") + 1] if "name" in args else target
            # Profile name may be ASCII while SSID stays the human-readable name.
            ssid = name if any(ord(c) > 127 for c in name) else (
                target if any(ord(c) > 127 for c in target) else name
            )
            # When target is BSSID, SSID is still the connection name if Chinese,
            # or we keep name as both. Tests pass Chinese as name.
            if ":" in target and all(len(p) == 2 for p in target.split(":")):
                ssid = name
            self.connections["u-new"] = (name, {"802-11-wireless.ssid": ssid,
                                                "802-11-wireless.mode": "infrastructure",
                                                "connection.interface-name": "wlan0",
                                                "connection.autoconnect-priority": "0"})
            if self.connect_error:
                return self.connect_error
            return "", 0
        if args[:3] == ["connection", "delete", "uuid"]:
            self.connections.pop(args[3], None)
            return "", 0
        if args[:3] == ["connection", "modify", "uuid"]:
            props = self.connections[args[3]][1]
            rest = args[4:]
            for k, v in zip(rest[::2], rest[1::2]):
                props[k] = v
            return "", 0
        if args[:2] == ["connection", "add"]:
            self.connections["u-hot2"] = ("Hotspot", {"802-11-wireless.mode": "ap"})
            return "", 0
        return "", 0


class Base(unittest.TestCase):
    def setUp(self):
        self.nm = FakeNM()
        patches = [
            mock.patch.object(_nm.subprocess, "run", self.nm),
            mock.patch.object(_nm.shutil, "which", return_value="/usr/bin/nmcli"),
            mock.patch.object(_nm, "_LOCK_PATHS", (os.path.join(tempfile.gettempdir(), "uw-test.lock"),)),
        ]
        for p in patches:
            p.start()
            self.addCleanup(p.stop)


class TerseTest(unittest.TestCase):
    def test_split_escapes(self):
        self.assertEqual(_nm.split_terse("a\\:b:c\\\\d:"), ["a:b", "c\\d", ""])

    def test_split_octal_ssid(self):
        # "咖啡店" UTF-8 as nmcli octal escapes under C locale
        raw = " :AA\\:BB\\:CC\\:00\\:00\\:03:\\345\\222\\226\\345\\225\\241\\345\\272\\227:1:2412 MHz:40:"
        fields = _nm.split_terse(raw)
        self.assertEqual(fields[2], "咖啡店")

    def test_error_mapping(self):
        self.assertIsInstance(_nm.error_from(4, "Error: Connection activation failed: "
                                                "Secrets were required, but not provided"), AuthError)
        self.assertIsInstance(_nm.error_from(10, "Error: No network with SSID 'x' found."), NotFoundError)
        self.assertIsInstance(_nm.error_from(8, "Error: NetworkManager is not running."),
                              NetworkManagerNotRunning)

    def test_missing_nmcli(self):
        with mock.patch.object(_nm.shutil, "which", return_value=None):
            with self.assertRaises(NetworkManagerNotRunning):
                wifi.status()


class WifiTest(Base):
    def test_scan_dedupes_and_sorts(self):
        aps = wifi.scan()
        self.assertEqual([a.ssid for a in aps], ["Home", "Office", "咖啡店:5G"])
        home = aps[0]
        self.assertTrue(home.in_use)
        self.assertEqual(home.bssid, "AA:BB:CC:00:00:01")
        self.assertEqual(home.frequency, 2437)
        self.assertFalse(aps[2].secured)

    def test_scan_raw(self):
        aps = wifi.scan(rescan=False, dedupe=False, include_hidden=True)
        self.assertEqual(len(aps), 5)
        self.assertIn(["device", "wifi", "list", "ifname", "wlan0", "--rescan", "no"], self.nm.calls)

    def test_status(self):
        st = wifi.status()
        self.assertTrue(st.connected)
        self.assertEqual((st.ssid, st.ip), ("Home", "192.168.0.134"))
        self.assertIsNone(st.signal)
        self.assertIn(["connection", "show", "uuid", "u-home"], self.nm.calls)

    def test_status_disabled(self):
        self.nm.radio = "disabled"
        self.nm.device["GENERAL.STATE"] = "20 (unavailable)"
        self.assertEqual(wifi.status().state, "disabled")

    def test_disable_keeps_radio_for_hotspot(self):
        wifi.disable()
        self.assertEqual(self.nm.radio, "enabled")
        self.assertFalse(wifi.is_enabled())
        self.assertEqual(wifi.status().state, "disabled")
        wifi.enable()
        self.assertTrue(wifi.is_enabled())
        # Office priority 20 > Home 10; both in scan → must prefer Office, not bare device connect
        self.assertIn(["connection", "up", "uuid", "u-office", "ifname", "wlan0"], self.nm.calls)
        self.assertNotIn(["device", "connect", "wlan0"], self.nm.calls)

    def test_enable_falls_back_when_none_in_range(self):
        orig = self.nm.handle

        def handle(args, fields):
            if args[:3] == ["device", "wifi", "list"]:
                return "", 0
            return orig(args, fields)

        self.nm.handle = handle
        wifi.enable()
        self.assertIn(["device", "connect", "wlan0"], self.nm.calls)

    def test_disable_radio(self):
        wifi.disable(radio=True)
        self.assertEqual(self.nm.radio, "disabled")

    def test_disconnect_downs_active_connection(self):
        wifi.disconnect()
        self.assertIn(["connection", "down", "uuid", "u-home"], self.nm.calls)

    def test_saved_excludes_hotspot(self):
        nets = wifi.saved()
        self.assertEqual([n.ssid for n in nets], ["Office", "Home"])
        self.assertEqual(nets[0].priority, 20)

    def test_connect_new_wrong_password_removes_profile(self):
        self.nm.connect_error = ("Error: Connection activation failed: Secrets were required, "
                                 "but not provided.", 4)
        with self.assertRaises(AuthError):
            wifi.connect("Cafe", "wrongpass")
        self.assertNotIn("u-new", self.nm.connections)

    def test_connect_new_binds_wlan0_and_priority(self):
        wifi.connect("Cafe", "goodpass1", priority=5)
        props = self.nm.connections["u-new"][1]
        self.assertEqual(props["connection.interface-name"], "wlan0")
        self.assertEqual(props["connection.autoconnect-priority"], "5")
        connect = [c for c in self.nm.calls if c[:3] == ["device", "wifi", "connect"]][0]
        self.assertEqual(connect[3:], ["Cafe", "password", "goodpass1", "ifname", "wlan0", "name", "Cafe"])

    def test_connect_new_prefers_bssid(self):
        wifi.connect("咖啡店", "goodpass1", bssid="AA:BB:CC:00:00:03")
        connect = [c for c in self.nm.calls if c[:3] == ["device", "wifi", "connect"]][0]
        self.assertEqual(connect[3], "AA:BB:CC:00:00:03")
        self.assertEqual(self.nm.connections["u-new"][0], "咖啡店")

    def test_connect_saved_uses_connection_up(self):
        wifi.connect("Home")
        self.assertIn(["connection", "up", "uuid", "u-home", "ifname", "wlan0"], self.nm.calls)

    def test_short_password_rejected(self):
        with self.assertRaises(InvalidArgumentError):
            wifi.connect("Cafe", "short")

    def test_forget_unknown(self):
        with self.assertRaises(NotFoundError):
            wifi.forget("Nope")

    def test_reorder(self):
        wifi.reorder(["Home", "Office"])
        self.assertEqual(self.nm.connections["u-home"][1]["connection.autoconnect-priority"], "20")
        self.assertEqual(self.nm.connections["u-office"][1]["connection.autoconnect-priority"], "10")

    def test_priority_range(self):
        with self.assertRaises(InvalidArgumentError):
            wifi.set_priority("Home", 1000)


class HotspotTest(Base):
    def test_status(self):
        st = hotspot.status()
        self.assertTrue(st.configured)
        self.assertFalse(st.active)
        self.assertEqual((st.ssid, st.password, st.security, st.channel, st.ip),
                         ("unihiker-AB12", "12345678", "wpa2", 6, "192.168.123.1"))

    def test_configure_open_recreates_without_security(self):
        hotspot.configure(ssid="Lab", security="open")
        add = [c for c in self.nm.calls if c[:2] == ["connection", "add"]][0]
        self.assertIn("p2p0", add)
        self.assertIn("shared", add)
        self.assertNotIn("802-11-wireless-security.psk", add)
        self.assertIn(["connection", "delete", "uuid", "u-hot"], self.nm.calls)

    def test_configure_wpa_mode(self):
        hotspot.configure(password="abcdefgh", security="wpa")
        add = [c for c in self.nm.calls if c[:2] == ["connection", "add"]][0]
        i = add.index("802-11-wireless-security.proto")
        self.assertEqual(add[i + 1], "wpa")
        self.assertIn("abcdefgh", add)

    def test_bad_security(self):
        with self.assertRaises(InvalidArgumentError):
            hotspot.configure(security="wep")


class MigrateTest(unittest.TestCase):
    CONF = """
ctrl_interface=/var/run/wpa_supplicant
update_config=1

network={
    ssid="Home"
    psk="12345678"
    priority=5
}
network={
    ssid="咖啡店"
    key_mgmt=NONE
}
network={
    ssid=4869646465
    psk=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
    scan_ssid=1
}
network={
    ssid="Corp"
    key_mgmt=WPA-EAP
    identity="me"
}
"""

    def test_migrate(self):
        with tempfile.TemporaryDirectory() as d:
            conf = os.path.join(d, "wpa_supplicant.conf")
            dest = os.path.join(d, "conns")
            with open(conf, "w", encoding="utf-8") as f:
                f.write(self.CONF)
            names = migrate.migrate(conf, dest)
            self.assertEqual(names, ["Home", "咖啡店", "Hidde"])
            self.assertFalse(os.path.exists(conf))
            self.assertTrue(os.path.exists(conf + ".migrated"))
            files = sorted(os.listdir(dest))
            self.assertEqual(len(files), 3)
            with open(os.path.join(dest, "Home.nmconnection"), encoding="utf-8") as f:
                home = f.read()
            self.assertIn("autoconnect-priority=5", home)
            self.assertIn("psk=12345678", home)
            self.assertIn("interface-name=wlan0", home)
            for name in files:
                mode = os.stat(os.path.join(dest, name)).st_mode & 0o777
                self.assertEqual(mode, 0o600)
            # running again on a restored file does not duplicate
            os.replace(conf + ".migrated", conf)
            self.assertEqual(migrate.migrate(conf, dest), [])


class WheelTest(unittest.TestCase):
    def test_build_wheel(self):
        sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
        import build_wheel
        with tempfile.TemporaryDirectory() as d:
            path = build_wheel.build(d)
            with zipfile.ZipFile(path) as zf:
                names = zf.namelist()
                self.assertTrue(os.path.basename(path).startswith("unihiker_m10_network-"))
                self.assertIn("unihiker_m10_network/wifi.py", names)
                meta = zf.read([n for n in names if n.endswith("METADATA")][0]).decode()
                self.assertIn("Name: unihiker-m10-network", meta)
                record = zf.read([n for n in names if n.endswith("RECORD")][0]).decode()
                self.assertIn("unihiker_m10_network/hotspot.py,sha256=", record)


if __name__ == "__main__":
    unittest.main()
