#!/bin/sh
# Alpine edge sysroot for cross-compiling the shell (with Skia) on an x86 CI
# runner. Usage: cross-sysroot.sh DIR [armv7|aarch64] (prints nothing on success)
set -e
S=$1
ARCH=${2:-armv7}
case "$ARCH" in
armv7)
	APK_ARCH=armv7
	TRIPLE=armv7-alpine-linux-musleabihf
	EXTRA_TRIPLES="armv7-unknown-linux-musleabihf armv7-linux-musleabihf arm-unknown-linux-musleabihf"
	;;
aarch64)
	APK_ARCH=aarch64
	TRIPLE=aarch64-alpine-linux-musl
	EXTRA_TRIPLES="aarch64-unknown-linux-musl aarch64-linux-musl"
	;;
*)
	echo "usage: $0 DIR [armv7|aarch64]" >&2
	exit 2
	;;
esac
sudo apt-get update -qq && sudo apt-get install -y -qq clang lld llvm libclang-dev pkg-config ninja-build python3 file
M=https://dl-cdn.alpinelinux.org/alpine/edge
curl -fsSL "$M/main/x86_64/" | grep -o 'apk-tools-static-[0-9][^"]*\.apk' | head -1 > /tmp/apkname
curl -fsSL "$M/main/x86_64/$(cat /tmp/apkname)" | tar -xz -C /tmp sbin/apk.static 2>/dev/null || true
mkdir -p "$S"
sudo /tmp/sbin/apk.static --arch "$APK_ARCH" -X $M/main -X $M/community -U --allow-untrusted --root "$S" --initdb --no-scripts \
	add musl-dev gcc g++ libgcc libstdc++-dev eudev-dev libinput-dev libdrm-dev mesa-dev libxkbcommon-dev fontconfig-dev freetype-dev libseat-dev gstreamer-dev gst-plugins-base-dev
sudo chown -R "$USER" "$S"
# Skia compiles with --target=<rust triple>: give that triple (and the short
# ones) the Alpine libstdc++ config headers and gcc dir
C=$(dirname "$(dirname "$(find "$S/usr/include/c++" -path '*/bits/c++config.h' | head -1)")")
V=$(dirname "$C")
for t in "$TRIPLE" $EXTRA_TRIPLES; do
	[ -e "$V/$t" ] || ln -s "$(basename "$C")" "$V/$t"
done
G=$(ls -d "$S"/usr/lib/gcc/*/ | head -1)
for t in "$TRIPLE" $EXTRA_TRIPLES; do
	[ -e "$S/usr/lib/gcc/$t" ] || ln -s "$(basename "$G")" "$S/usr/lib/gcc/$t"
done
