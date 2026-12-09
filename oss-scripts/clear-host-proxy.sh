#!/bin/bash
# 清除宿主机失效的 http(s)_proxy 等环境配置，避免 chroot/apt 走死代理。
# 在仓库根目录执行: sudo ./oss-scripts/clear-host-proxy.sh
set -e
if [ "$(id -u)" -ne 0 ]; then
	echo "请用 root 运行: sudo $0"
	exit 1
fi

ENV_FILE=/etc/environment
if [ -f "$ENV_FILE" ]; then
	cp -a "$ENV_FILE" "${ENV_FILE}.bak.$(date +%Y%m%d%H%M%S)"
	sed -i -E '/^[#[:space:]]*(http_proxy|https_proxy|HTTP_PROXY|HTTPS_PROXY|ftp_proxy|FTP_PROXY|all_proxy|ALL_PROXY|no_proxy|NO_PROXY)=/d' "$ENV_FILE"
	echo "已清理 $ENV_FILE"
	echo "----"
	cat "$ENV_FILE"
	echo "----"
else
	echo "无 $ENV_FILE"
fi

# 常见 apt 代理片段
rm -f /etc/apt/apt.conf.d/proxy.conf /etc/apt/apt.conf.d/95proxies 2>/dev/null || true
find /etc/apt/apt.conf.d -type f -print0 2>/dev/null \
	| xargs -0 grep -l -iE 'Proxy|Acquire::http::Proxy' 2>/dev/null \
	| while read -r f; do
		echo "发现 apt 代理配置: $f（请人工确认后删除）"
	done

echo "完成。请重新开一个终端再跑 ./build.sh rootfs（旧 shell 可能仍带着代理环境变量）。"
echo "当前 shell 可先执行:"
echo "  unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY all_proxy ALL_PROXY ftp_proxy FTP_PROXY"
