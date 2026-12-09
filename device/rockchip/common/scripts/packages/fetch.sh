#!/usr/bin/env bash
# Download packages Release assets listed in manifest.json and restore into dest/.
#
# Usage:
#   ./scripts/packages/fetch.sh
#   ./scripts/packages/fetch.sh /path/to/manifest.json
#
# Env:
#   GH_REPO=owner/repo     override github owner/repo for URL join (scheme B)
#   RK_PACKAGES_SKIP_EXISTING=1  skip asset if sha256 already matches at dest

set -euo pipefail
# shellcheck source=/dev/null
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

require_cmd python3 curl sha256sum 7z

MANIFEST_PATH="${1:-$MANIFEST_JSON}"
if [ ! -f "$MANIFEST_PATH" ]; then
	echo "Error: manifest not found: $MANIFEST_PATH" >&2
	exit 1
fi

REPO="$(github_owner_repo)"
TAG="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["packages_tag"])' "$MANIFEST_PATH")"
mkdir -p "$DOWNLOAD_DIR"

echo "Repo=$REPO tag=$TAG"
echo "Manifest=$MANIFEST_PATH"

export REPO_ROOT DOWNLOAD_DIR MANIFEST_PATH REPO TAG
export RK_PACKAGES_SKIP_EXISTING="${RK_PACKAGES_SKIP_EXISTING:-0}"

python3 <<'PY'
import hashlib, json, os, subprocess, sys
from pathlib import Path

repo_root = Path(os.environ["REPO_ROOT"])
download_dir = Path(os.environ["DOWNLOAD_DIR"])
manifest = json.loads(Path(os.environ["MANIFEST_PATH"]).read_text(encoding="utf-8"))
repo = os.environ["REPO"]
tag = os.environ["TAG"]
skip_existing = os.environ.get("RK_PACKAGES_SKIP_EXISTING", "0") == "1"

assets = manifest.get("assets") or []
if not assets:
    print("Error: manifest has no assets", file=sys.stderr)
    sys.exit(1)

def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

def download(url: str, dest: Path) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_suffix(dest.suffix + ".partial")
    if tmp.exists():
        tmp.unlink()
    subprocess.check_call(
        [
            "curl", "-fL", "--retry", "3", "--retry-delay", "2",
            "-o", str(tmp), url,
        ]
    )
    tmp.replace(dest)

ok = 0
for asset in assets:
    name = asset["file"]
    expect = asset["sha256"]
    size = int(asset.get("size") or 0)
    dest_rel = asset["dest"]
    kind = asset["kind"]
    url = f"https://github.com/{repo}/releases/download/{tag}/{name}"
    cache = download_dir / name
    dest_dir = repo_root / dest_rel

    print(f"\n==> {name} ({kind})")
    need_download = True
    if cache.is_file() and sha256_file(cache) == expect:
        print(f"cache hit {cache}")
        need_download = False
    if need_download:
        print(f"GET {url}")
        download(url, cache)
    got = sha256_file(cache)
    if got != expect:
        print(f"Error: sha256 mismatch for {name}\n  expect {expect}\n  got    {got}", file=sys.stderr)
        sys.exit(1)
    if size and cache.stat().st_size != size:
        print(f"Warning: size mismatch for {name}: manifest={size} file={cache.stat().st_size}", file=sys.stderr)

    dest_dir.mkdir(parents=True, exist_ok=True)
    if name.endswith(".7z"):
        # Extract flat into dest_dir
        print(f"7z x → {dest_dir}")
        subprocess.check_call(
            ["7z", "x", "-y", f"-o{dest_dir}", str(cache)],
            stdout=subprocess.DEVNULL,
        )
    else:
        target = dest_dir / name
        if skip_existing and target.is_file() and sha256_file(target) == expect:
            print(f"skip existing {target}")
        else:
            print(f"install → {target}")
            # copy from cache (keep cache for reruns)
            subprocess.check_call(["cp", "-f", str(cache), str(target)])
    ok += 1

print(f"\nFetched and installed {ok} asset(s).")
PY
