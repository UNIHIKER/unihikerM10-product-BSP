#!/usr/bin/env python3
"""Pack files from a directory into independent ~VOLUME-byte 7z archives.

Usage:
  _binpack_7z.py SRC_DIR OUT_DIR PREFIX VOLUME_BYTES EXCLUDE_CSV

EXCLUDE_CSV: comma-separated basenames to skip (e.g. packages.list,requirements.txt)
Emits created archive paths on stdout (one per line).
"""
from __future__ import annotations

import subprocess
import sys
from pathlib import Path


def main() -> int:
    if len(sys.argv) < 5:
        print(__doc__, file=sys.stderr)
        return 2

    src = Path(sys.argv[1])
    out_dir = Path(sys.argv[2])
    prefix = sys.argv[3]
    volume = int(sys.argv[4])
    excludes = set()
    if len(sys.argv) > 5 and sys.argv[5].strip():
        excludes = {x.strip() for x in sys.argv[5].split(",") if x.strip()}

    if not src.is_dir():
        print(f"Error: not a directory: {src}", file=sys.stderr)
        return 1

    files: list[Path] = []
    for p in sorted(src.iterdir(), key=lambda x: x.name.lower()):
        if not p.is_file():
            continue
        if p.name in excludes:
            continue
        if p.suffix.lower() == ".md" or p.name.upper() == "README":
            continue
        files.append(p)

    if not files:
        print(f"Warning: no files to pack in {src}", file=sys.stderr)
        return 0

    buckets: list[list[Path]] = []
    current: list[Path] = []
    size = 0
    for f in files:
        sz = f.stat().st_size
        # Single file larger than volume: own archive (GitHub allows < 2GiB).
        if sz > volume:
            if current:
                buckets.append(current)
                current = []
                size = 0
            buckets.append([f])
            continue
        if current and size + sz > volume:
            buckets.append(current)
            current = []
            size = 0
        current.append(f)
        size += sz
    if current:
        buckets.append(current)

    out_dir.mkdir(parents=True, exist_ok=True)
    for i, bucket in enumerate(buckets, 1):
        archive = out_dir / f"{prefix}-{i:03d}.7z"
        if archive.exists():
            archive.unlink()
        cmd = ["7z", "a", "-t7z", "-mx=0", "-bso0", "-bsp0", str(archive)]
        cmd += [f.name for f in bucket]
        subprocess.check_call(cmd, cwd=str(src))
        print(archive)

    return 0


if __name__ == "__main__":
    sys.exit(main())
