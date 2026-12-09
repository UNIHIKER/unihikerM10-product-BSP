# shared by scripts/packages/*.sh — source from those scripts only
# shellcheck shell=bash

if [ -n "${_RK_PACKAGES_COMMON_LOADED:-}" ]; then
	return 0 2>/dev/null || exit 0
fi
_RK_PACKAGES_COMMON_LOADED=1

PACKAGES_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$PACKAGES_SCRIPT_DIR/../.." && pwd)"
PACKAGES_DIR="$REPO_ROOT/rootfs/product/packages"
STAGING_DIR="$PACKAGES_DIR/.release-staging"
DOWNLOAD_DIR="$PACKAGES_DIR/.download-cache"
MANIFEST_JSON="$PACKAGES_DIR/manifest.json"

# ~300MiB independent 7z volumes (not 7z multi-volume split)
VOLUME_BYTES="${RK_PACKAGES_VOLUME_BYTES:-$((300 * 1024 * 1024))}"

# kind -> source directory (relative to PACKAGES_DIR) for directory assets
DIR_KINDS=(apt pip311 pip312)

dir_kind_src() {
	case "$1" in
	apt) echo "apt-offline" ;;
	pip311) echo "pip311-offline" ;;
	pip312) echo "pip312-offline" ;;
	*) return 1 ;;
	esac
}

dir_kind_dest() {
	# paths relative to REPO_ROOT, trailing slash
	case "$1" in
	apt) echo "rootfs/product/packages/apt-offline/" ;;
	pip311) echo "rootfs/product/packages/pip311-offline/" ;;
	pip312) echo "rootfs/product/packages/pip312-offline/" ;;
	*) return 1 ;;
	esac
}

# Single-file assets that are uploaded as-is (name -> kind)
# dest is always rootfs/product/packages/
SINGLE_FILES=(
	"pyenv-offline.tar.gz:pyenv"
	"python-3.12.unihiker.tar.gz:python"
	"SIoT042.tar.gz:siot"
)

packages_tag_for_version() {
	local v="$1"
	v="${v#v}"
	echo "packages-v${v}"
}

normalize_version() {
	local v="$1"
	v="${v#v}"
	echo "$v"
}

require_cmd() {
	local c
	for c in "$@"; do
		command -v "$c" >/dev/null 2>&1 || {
			echo "Error: required command not found: $c" >&2
			exit 1
		}
	done
}

# Print owner/repo. Override with GH_REPO=owner/repo.
github_owner_repo() {
	if [ -n "${GH_REPO:-}" ]; then
		echo "$GH_REPO"
		return 0
	fi
	local url
	url="$(git -C "$REPO_ROOT" remote get-url origin 2>/dev/null || true)"
	[ -n "$url" ] || {
		echo "Error: cannot resolve GitHub repo (set GH_REPO=owner/repo)" >&2
		exit 1
	}
	# git@github.com:OWNER/REPO.git  or  https://github.com/OWNER/REPO.git
	url="${url%.git}"
	if [[ "$url" =~ github.com[:/]([^/]+)/([^/]+)$ ]]; then
		echo "${BASH_REMATCH[1]}/${BASH_REMATCH[2]}"
		return 0
	fi
	echo "Error: origin is not a github.com remote: $url (set GH_REPO=owner/repo)" >&2
	exit 1
}

github_release_asset_url() {
	local tag="$1" file="$2"
	local repo
	repo="$(github_owner_repo)"
	echo "https://github.com/${repo}/releases/download/${tag}/${file}"
}
