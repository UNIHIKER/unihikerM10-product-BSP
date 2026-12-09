# unihiker-m10-network

Wi-Fi and hotspot control for [UNIHIKER M10](https://www.unihiker.com/), backed by NetworkManager (`nmcli`).

- **Distribution name (PyPI):** `unihiker-m10-network`
- **Import name:** `unihiker_m10_network`

## Install

```bash
pip install unihiker-m10-network
```

On the board image this package is built offline with `build_wheel.py` (stdlib only) and installed into Python 3.11 and 3.12.

## Usage

```python
from unihiker_m10_network import wifi, hotspot

print(wifi.status())
networks = wifi.scan()
wifi.connect("MySSID", "password")

hotspot.start(ssid="unihiker-AP", password="12345678")
hotspot.stop()
```

Requires `nmcli` (NetworkManager) on the system. Pure Python, no third-party dependencies.

## Build a wheel (offline / board)

```bash
python3 build_wheel.py --out dist
```

Or with a normal packaging toolchain (needs setuptools):

```bash
python3 -m pip install build
python3 -m build
```

## License

GPL-2.0-only, consistent with the repository's top-level `LICENSE`, unless otherwise noted for third-party components.
