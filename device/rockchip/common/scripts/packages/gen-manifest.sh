#!/usr/bin/env bash
# Build rootfs/product/packages/manifest.json from .release-staging/.
#
# Usage:
#   ./scripts/packages/pack.sh
#   ./scripts/packages/gen-manifest.sh 0.5.0
#
# Writes packages_tag=packages-v<version> and per-asset file/sha256/size/kind/dest.
# Download URLs are NOT stored (scheme B): fetch.sh joins tag + file.

set -euo pipefail
# shellcheck source=/dev/null
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

require_cmd python3 sha256sum

VERSION="$(normalize_version "${1:-}")"
if [ -z "$VERSION" ]; then
	echo "Usage: $0 <version>   e.g. $0 0.5.0" >&2
	exit 1
fi
TAG="$(packages_tag_for_version "$VERSION")"

if [ ! -d "$STAGING_DIR" ] || [ -z "$(ls -A "$STAGING_DIR" 2>/dev/null || true)" ]; then
	echo "Error: staging empty: $STAGING_DIR (run ./scripts/packages/pack.sh first)" >&2
	exit 1
fi

export MANIFEST_JSON STAGING_DIR REPO_ROOT VERSION TAG
python3 <<'PY'
import json, os, re
from pathlib import Path

staging = Path(os.environ["STAGING_DIR"])
manifest_path = Path(os.environ["MANIFEST_JSON"])
version = os.environ["VERSION"]
tag = os.environ["TAG"]

def kind_dest_for(name: str):
    m = re.match(r"^(apt|pip311|pip312)-\d{3}\.7z$", name)
    if m:
        k = m.group(1)
        dest = {
            "apt": "rootfs/product/packages/apt-offline/",
            "pip311": "rootfs/product/packages/pip311-offline/",
            "pip312": "rootfs/product/packages/pip312-offline/",
        }[k]
        return k, dest
    singles = {
        "pyenv-offline.tar.gz": ("pyenv", "rootfs/product/packages/"),
        "python-3.12.unihiker.tar.gz": ("python", "rootfs/product/packages/"),
        "SIoT042.tar.gz": ("siot", "rootfs/product/packages/"),
    }
    if name in singles:
        return singles[name]
    return None, None

assets = []
for path in sorted(staging.iterdir(), key=lambda p: p.name.lower()):
    if not path.is_file():
        continue
    kind, dest = kind_dest_for(path.name)
    if kind is None:
        raise SystemExit(f"Error: unrecognized staging file: {path.name}")
    # sha256
    import hashlib
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    assets.append({
        "kind": kind,
        "file": path.name,
        "sha256": h.hexdigest(),
        "size": path.stat().st_size,
        "dest": dest,
    })

doc = {
    "version": version,
    "packages_tag": tag,
    "assets": assets,
}
manifest_path.parent.mkdir(parents=True, exist_ok=True)
manifest_path.write_text(json.dumps(doc, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
print(f"Wrote {manifest_path} ({len(assets)} assets, tag={tag})")
PY

echo "Next: ./scripts/packages/upload.sh $VERSION"
echo "  (requires GitHub CLI: gh auth login)"
