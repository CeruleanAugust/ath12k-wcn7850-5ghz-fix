#!/usr/bin/env bash
# Patched ath12k/ath12k_wifi7: fix the WCN7850 5 GHz loss on 7.3.x kernels.
# Arch/CachyOS. Requires: kernel headers package (e.g. linux-cachyos-headers), curl, tar, make.
# Usage: sudo ./rebuild.sh [uname -r version]   (defaults to the running kernel)
set -euo pipefail

K="${1:-$(uname -r)}"
V="$(cut -d- -f1 <<<"$K")"          # 7.3.6-3-cachyos -> 7.3.6 (kernel.org version)
B="/usr/lib/modules/$K/build"
HERE="$(dirname "$(readlink -f "$0")")"
[ -f "$HERE/fix-5ghz.patch" ] || { echo "fix-5ghz.patch not found next to the script"; exit 1; }
[ -d "$B" ] || { echo "no build dir for $K — install this kernel's headers package"; exit 1; }

# match the kernel's compiler (CachyOS/Arch clang builds need the clang from CONFIG_CC_VERSION_TEXT)
CC=gcc; LD=ld
if grep -q 'CONFIG_CC_VERSION_TEXT="clang' "$B/.config" 2>/dev/null || \
   zcat /proc/config.gz 2>/dev/null | grep -q 'CONFIG_CC_VERSION_TEXT="clang'; then
  CC=clang
  command -v ld.lld >/dev/null && LD=ld.lld
  echo "kernel built with clang — using CC=clang LD=$LD (check version: $(clang --version | head -1))"
fi

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
echo "downloading linux-$V sources..."
curl -fL -o "$WORK/src.tar.xz" "https://cdn.kernel.org/pub/linux/kernel/v${V%%.*}.x/linux-$V.tar.xz"
tar -xf "$WORK/src.tar.xz" -C "$WORK" "linux-$V/drivers/net/wireless/ath/ath12k"

echo "applying fix-5ghz.patch..."
patch -p1 -d "$WORK/linux-$V" < "$HERE/fix-5ghz.patch"

echo "building..."
M="$WORK/linux-$V/drivers/net/wireless/ath/ath12k"
make -C "$B" M="$M" CC="$CC" LD="$LD" modules -j"$(nproc)"

echo "installing into updates/ (takes precedence over the stock module)..."
install -Dm644 "$M/ath12k.ko"             "/usr/lib/modules/$K/updates/ath12k.ko"
install -Dm644 "$M/wifi7/ath12k_wifi7.ko" "/usr/lib/modules/$K/updates/ath12k_wifi7.ko"
depmod -a "$K"

cat <<EOF

Done for kernel $K. Apply without rebooting:
  sudo modprobe -r ath12k_wifi7 ath12k && sudo modprobe ath12k_wifi7
Rollback:
  sudo rm /usr/lib/modules/$K/updates/ath12k*.ko && sudo depmod -a $K
Verify:
  iw dev <wlan> scan freq 5180 5200 5220 5240 | grep -c '^BSS'
EOF
