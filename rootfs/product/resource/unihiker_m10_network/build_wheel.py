#!/usr/bin/env python3
"""Build a py3-none-any wheel of unihiker-m10-network with the standard library only.

The rootfs is built offline and Python 3.12 has no setuptools by default,
so `pip install .` cannot run there. This writes a PyPI-compatible wheel
directly (same layout as `python -m build`).

Distribution name: unihiker-m10-network
Import package:    unihiker_m10_network

    python3 build_wheel.py --out DIR
"""

import argparse
import base64
import hashlib
import os
import re
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
# PyPI / METADATA 用带连字符的发行名；wheel 文件名与 dist-info 用 PEP 503 规范化名。
DIST_NAME = "unihiker-m10-network"
NORMALIZED_NAME = "unihiker_m10_network"
PKG = "unihiker_m10_network"


def _version():
    with open(os.path.join(HERE, PKG, "__init__.py"), encoding="utf-8") as f:
        m = re.search(r'^__version__\s*=\s*"([^"]+)"', f.read(), re.M)
    if not m:
        raise SystemExit("no __version__ in __init__.py")
    return m.group(1)


def _record_line(arcname, data):
    digest = base64.urlsafe_b64encode(hashlib.sha256(data).digest()).rstrip(b"=").decode()
    return f"{arcname},sha256={digest},{len(data)}"


def _readme():
    path = os.path.join(HERE, "README.md")
    if not os.path.isfile(path):
        return ""
    with open(path, encoding="utf-8") as f:
        return f.read().strip()


def build(out_dir):
    version = _version()
    dist_info = f"{NORMALIZED_NAME}-{version}.dist-info"
    wheel_path = os.path.join(out_dir, f"{NORMALIZED_NAME}-{version}-py3-none-any.whl")
    os.makedirs(out_dir, exist_ok=True)

    files = []
    pkg_dir = os.path.join(HERE, PKG)
    for name in sorted(os.listdir(pkg_dir)):
        if name.endswith(".py"):
            with open(os.path.join(pkg_dir, name), "rb") as f:
                files.append((f"{PKG}/{name}", f.read()))

    readme = _readme()
    description = (
        "Wi-Fi and hotspot control for UNIHIKER M10 (NetworkManager / nmcli backend)"
    )
    meta_lines = [
        "Metadata-Version: 2.1",
        f"Name: {DIST_NAME}",
        f"Version: {version}",
        f"Summary: {description}",
        "Author: DFRobot / UNIHIKER",
        "License: MIT",
        "Requires-Python: >=3.9",
        "Classifier: Development Status :: 4 - Beta",
        "Classifier: Intended Audience :: Developers",
        "Classifier: License :: OSI Approved :: MIT License",
        "Classifier: Operating System :: POSIX :: Linux",
        "Classifier: Programming Language :: Python :: 3",
        "Classifier: Programming Language :: Python :: 3 :: Only",
        "Classifier: Topic :: System :: Networking",
        "Project-URL: Homepage, https://www.unihiker.com/",
    ]
    if readme:
        meta_lines.append("Description-Content-Type: text/markdown")
        meta_lines.append("")
        meta_lines.append(readme)
    else:
        meta_lines.append("")
    metadata = ("\n".join(meta_lines) + "\n").encode()

    wheel = (
        "Wheel-Version: 1.0\n"
        f"Generator: {NORMALIZED_NAME} build_wheel.py\n"
        "Root-Is-Purelib: true\n"
        "Tag: py3-none-any\n"
    ).encode()
    files.append((f"{dist_info}/METADATA", metadata))
    files.append((f"{dist_info}/WHEEL", wheel))
    files.append((f"{dist_info}/top_level.txt", f"{PKG}\n".encode()))
    license_path = os.path.join(HERE, "LICENSE")
    if os.path.isfile(license_path):
        with open(license_path, "rb") as f:
            files.append((f"{dist_info}/LICENSE", f.read()))

    record = [_record_line(n, d) for n, d in files]
    record.append(f"{dist_info}/RECORD,,")
    files.append((f"{dist_info}/RECORD", ("\n".join(record) + "\n").encode()))

    with zipfile.ZipFile(wheel_path, "w", zipfile.ZIP_DEFLATED) as zf:
        for arcname, data in files:
            info = zipfile.ZipInfo(arcname, date_time=(2026, 1, 1, 0, 0, 0))
            info.external_attr = 0o644 << 16
            info.compress_type = zipfile.ZIP_DEFLATED
            zf.writestr(info, data)
    return wheel_path


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", default=os.path.join(HERE, "dist"))
    print(build(parser.parse_args().out))


if __name__ == "__main__":
    main()
