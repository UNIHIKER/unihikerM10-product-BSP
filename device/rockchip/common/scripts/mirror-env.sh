# 统一软件源：RK_MIRROR=official|aliyun|tuna|ustc（默认 official）
# 兼容旧名：PRODUCT_MIRROR / APT_MIRROR / RK_DEBIAN_MIRROR / PIP_INDEX_URL
#
# 导出：
#   RK_MIRROR
#   RK_APT_MIRROR_URL / RK_APT_SECURITY_URL
#   RK_PIP_INDEX_URL / RK_PIP_TRUSTED_HOST（官方时 TRUSTED 为空）
#
# 用法: source "$RK_SCRIPTS_DIR/mirror-env.sh"   # 或随 build-env.sh 自动加载

# 若已带完整 PyPI URL，保留；否则由 RK_MIRROR 推导
_rk_pip_override="${PIP_INDEX_URL:-}"

_rk_m="${RK_MIRROR:-${PRODUCT_MIRROR:-${APT_MIRROR:-${RK_DEBIAN_MIRROR:-official}}}}"
case "$_rk_m" in
	http://*|https://*)
		# 罕见：直接给 Debian 镜像根 URL
		export RK_MIRROR="custom"
		export RK_APT_MIRROR_URL="$_rk_m"
		export RK_APT_SECURITY_URL="$_rk_m"
		export RK_PIP_INDEX_URL="${_rk_pip_override:-https://pypi.org/simple}"
		export RK_PIP_TRUSTED_HOST="${PIP_TRUSTED_HOST:-}"
		;;
	aliyun)
		export RK_MIRROR=aliyun
		export RK_APT_MIRROR_URL="https://mirrors.aliyun.com/debian"
		export RK_APT_SECURITY_URL="https://mirrors.aliyun.com/debian-security"
		export RK_PIP_INDEX_URL="${_rk_pip_override:-https://mirrors.aliyun.com/pypi/simple}"
		export RK_PIP_TRUSTED_HOST="${PIP_TRUSTED_HOST:-mirrors.aliyun.com}"
		;;
	tuna)
		export RK_MIRROR=tuna
		export RK_APT_MIRROR_URL="https://mirrors.tuna.tsinghua.edu.cn/debian"
		export RK_APT_SECURITY_URL="https://mirrors.tuna.tsinghua.edu.cn/debian-security"
		export RK_PIP_INDEX_URL="${_rk_pip_override:-https://pypi.tuna.tsinghua.edu.cn/simple}"
		export RK_PIP_TRUSTED_HOST="${PIP_TRUSTED_HOST:-pypi.tuna.tsinghua.edu.cn}"
		;;
	ustc)
		export RK_MIRROR=ustc
		export RK_APT_MIRROR_URL="http://mirrors.ustc.edu.cn/debian"
		export RK_APT_SECURITY_URL="http://mirrors.ustc.edu.cn/debian-security"
		export RK_PIP_INDEX_URL="${_rk_pip_override:-https://mirrors.ustc.edu.cn/pypi/simple}"
		export RK_PIP_TRUSTED_HOST="${PIP_TRUSTED_HOST:-mirrors.ustc.edu.cn}"
		;;
	*)
		export RK_MIRROR=official
		export RK_APT_MIRROR_URL="http://deb.debian.org/debian"
		export RK_APT_SECURITY_URL="http://security.debian.org/debian-security"
		export RK_PIP_INDEX_URL="${_rk_pip_override:-https://pypi.org/simple}"
		export RK_PIP_TRUSTED_HOST="${PIP_TRUSTED_HOST:-}"
		;;
esac

# 构建期脚本仍认这些旧变量名
export APT_MIRROR="$RK_MIRROR"
export RK_DEBIAN_MIRROR="$RK_MIRROR"
export PRODUCT_MIRROR="$RK_MIRROR"
export PIP_INDEX_URL="$RK_PIP_INDEX_URL"
if [ -n "$RK_PIP_TRUSTED_HOST" ]; then
	export PIP_TRUSTED_HOST="$RK_PIP_TRUSTED_HOST"
else
	unset PIP_TRUSTED_HOST 2>/dev/null || true
fi

unset _rk_m _rk_pip_override
