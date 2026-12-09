#!/usr/bin/env bash
# Upload .release-staging/ assets to GitHub Release tag packages-v<version>.
# Does NOT upload firmware images (those use tag v<version> separately).
#
# Usage:
#   ./scripts/packages/pack.sh
#   ./scripts/packages/gen-manifest.sh 0.5.0
#   ./scripts/packages/upload.sh 0.5.0
#
# Prereq: gh (GitHub CLI) installed and authenticated.
# Env:
#   GH_REPO=owner/repo   override origin remote

set -euo pipefail
# shellcheck source=/dev/null
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

require_cmd gh

VERSION="$(normalize_version "${1:-}")"
if [ -z "$VERSION" ]; then
	echo "Usage: $0 <version>   e.g. $0 0.5.0" >&2
	exit 1
fi
TAG="$(packages_tag_for_version "$VERSION")"
REPO="$(github_owner_repo)"

if [ ! -f "$MANIFEST_JSON" ]; then
	echo "Error: missing $MANIFEST_JSON (run gen-manifest.sh first)" >&2
	exit 1
fi
if [ ! -d "$STAGING_DIR" ] || [ -z "$(ls -A "$STAGING_DIR" 2>/dev/null || true)" ]; then
	echo "Error: staging empty: $STAGING_DIR" >&2
	exit 1
fi

# Ensure manifest tag matches CLI version
manifest_tag="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["packages_tag"])' "$MANIFEST_JSON")"
if [ "$manifest_tag" != "$TAG" ]; then
	echo "Error: manifest packages_tag=$manifest_tag but upload target is $TAG" >&2
	echo "Re-run: ./scripts/packages/gen-manifest.sh $VERSION" >&2
	exit 1
fi

echo "Uploading to $REPO release $TAG"
if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
	echo "Release $TAG already exists; will upload/overwrite assets"
else
	gh release create "$TAG" \
		--repo "$REPO" \
		--title "$TAG" \
		--notes "Offline build resources for firmware v${VERSION} (apt/pip/pyenv/python/SIoT). Not a flashable image."
fi

# Also attach manifest for convenience (fetch still prefers in-tree copy)
cp -f "$MANIFEST_JSON" "$STAGING_DIR/manifest.json"

shopt -s nullglob
files=("$STAGING_DIR"/*)
gh release upload "$TAG" --repo "$REPO" --clobber "${files[@]}"

echo "Uploaded ${#files[@]} file(s) to https://github.com/${REPO}/releases/tag/${TAG}"
echo "Commit and push $MANIFEST_JSON if it changed."
echo "Firmware image (if any) should use tag v${VERSION}, not $TAG."
