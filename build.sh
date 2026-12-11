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

./scripts/feeds update -a
./scripts/feeds install -a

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
