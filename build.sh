#!/bin/bash
# 在本仓库里直接构建 Meow MEOX3000（RY7981B-3K 模块，MT7981）的 OpenWrt 固件。
#
# 用法: ./build.sh [要加的包] [要去掉的包]
#
# 产物写到 firmware/，并用 board/verify_image.py 校验端口映射后才算成功。
set -euo pipefail

EXTRA="${1:-}"
REMOVE="${2:-kmod-phy-aquantia}"
ROOT="$(cd "$(dirname "$0")" && pwd)"

cd "$ROOT"

# video feed 只托管在 github.com，本机访问不稳定；本配置不用它的任何包
cp feeds.conf.default feeds.conf
sed -i 's|^src-git video|#src-git video|' feeds.conf

# local/ 是本机私有的镜像覆盖层（含 WiFi 密钥与校园网账号），不进仓库
if [ -d "$ROOT/local" ]; then
	rm -rf files
	cp -a "$ROOT/local" files
fi

# Argon 主题与 OpenClash 不在官方 feed 里，固定版本后放进 package/ 参与构建
# github.com 直连不通时，Argon 可从镜像取: https://gitcode.com/gh_mirrors/lu/luci-theme-argon.git
ARGON_COMMIT=18aebbe2a76f1047a8fd5d1ff26bf7c0e7eb834d
OPENCLASH_REF=v0.48.002

fetch_ref() {
	local dest="$1" repo="$2" ref="$3"
	if [ -f "$dest/.pinned-ref" ] && [ "$(cat "$dest/.pinned-ref")" = "$ref" ]; then
		return 0
	fi
	rm -rf "$dest"
	mkdir -p "$dest"
	git -C "$dest" init -q
	git -C "$dest" remote add origin "$repo"
	git -C "$dest" fetch -q --depth=1 origin "$ref"
	git -C "$dest" checkout -q FETCH_HEAD
	echo "$ref" > "$dest/.pinned-ref"
}

fetch_ref package/luci-theme-argon https://github.com/jerrykuku/luci-theme-argon.git "$ARGON_COMMIT"
fetch_ref .cache/openclash https://github.com/vernesong/OpenClash.git "$OPENCLASH_REF"
rm -rf package/luci-app-openclash
cp -a .cache/openclash/luci-app-openclash package/

# 默认用 Argon 主题，公开镜像与本地镜像都生效
mkdir -p files/etc/uci-defaults
cat > files/etc/uci-defaults/99-meox3000-theme <<'EOF'
uci -q set luci.main.mediaurlbase='/luci-static/argon'
uci -q commit luci
exit 0
EOF

./scripts/feeds update -a
./scripts/feeds install -a

# 包级构建依赖是 Makefile 里所有变体的并集，libcurl-gnutls 的无条件 +libgnutls
# 会让只用 mbedtls 的配置也去构建 gnutls，改成只在选中该变体时依赖
sed -i 's|^  DEPENDS:=+libgnutls +libidn2 +zlib$|  DEPENDS:=+PACKAGE_libcurl-gnutls:libgnutls +libidn2 +zlib|' \
	feeds/packages/net/curl/Makefile

cp "$ROOT/meox3000.config" .config
for p in $EXTRA; do
	echo "CONFIG_PACKAGE_$p=y" >> .config
done
for p in $REMOVE; do
	echo "# CONFIG_PACKAGE_$p is not set" >> .config
done
make defconfig

make download -j"$(nproc)"
make -j"$(nproc)"

mkdir -p "$ROOT/firmware"
rm -f "$ROOT"/firmware/*.bin "$ROOT"/firmware/*.sha256
cp bin/targets/mediatek/filogic/*squashfs-sysupgrade.bin "$ROOT/firmware/"

python3 "$ROOT/board/verify_image.py" "$ROOT"/firmware/*squashfs-sysupgrade.bin
( cd "$ROOT/firmware" && sha256sum ./*.bin > sha256sums && cat sha256sums )
