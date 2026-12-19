#!/bin/sh
# Cross-compile the shell for the phone (Alpine musl + Skia) on an x86 CI
# runner. Usage: cross-shell.sh SYSROOT OUT [strip] [armv7|aarch64]
set -e
SYSROOT=$(readlink -f "$1"); OUT=$(realpath -m "$2")
ARCH=${4:-armv7}
case "$ARCH" in
armv7)
	T=armv7-alpine-linux-musleabihf
	TARGET=armv7-unknown-linux-musleabihf
	CPUFLAGS="-mcpu=cortex-a7 -mfpu=neon-vfpv4 -mfloat-abi=hard"
	RUSTFLAGS="-C target-feature=-crt-static -C target-cpu=cortex-a7 -C target-feature=+neon,+vfp4"
	CCVAR=CC_armv7_unknown_linux_musleabihf
	CXXVAR=CXX_armv7_unknown_linux_musleabihf
	ARVAR=AR_armv7_unknown_linux_musleabihf
	LINKVAR=CARGO_TARGET_ARMV7_UNKNOWN_LINUX_MUSLEABIHF_LINKER
	;;
aarch64)
	T=aarch64-alpine-linux-musl
	TARGET=aarch64-unknown-linux-musl
	CPUFLAGS="-mcpu=cortex-a53"
	RUSTFLAGS="-C target-feature=-crt-static -C target-cpu=cortex-a53"
	CCVAR=CC_aarch64_unknown_linux_musl
	CXXVAR=CXX_aarch64_unknown_linux_musl
	ARVAR=AR_aarch64_unknown_linux_musl
	LINKVAR=CARGO_TARGET_AARCH64_UNKNOWN_LINUX_MUSL_LINKER
	;;
*)
	echo "usage: $0 SYSROOT OUT [strip] [armv7|aarch64]" >&2
	exit 2
	;;
esac
# skia-bindings asks host `g++ -dumpversion` and adds /usr/include/c++/<ver>
# to clang's flags. Ubuntu's g++ (13/14) differs from Alpine edge's (15), so
# without this shim Skia builds against incompatible host libstdc++ headers.
V=$(dirname "$(dirname "$(find "$SYSROOT/usr/include/c++" -path '*/bits/c++config.h' | head -1)")")
SV=$(basename "$V")
SHIM=$(mktemp -d)
cat > "$SHIM/g++" <<EOF
#!/bin/sh
if [ "\$1" = -dumpversion ]; then echo "$SV"; exit 0; fi
exec /usr/bin/g++ "\$@"
EOF
chmod +x "$SHIM/g++"
PATH="$SHIM:$PATH"
export PATH
# Our triple wins: cc-rs adds --target=arm-unknown-..., which clang can't
# match with the Alpine gcc install (no C++ headers)
for c in clang clang++; do
	o=/tmp/cc-$ARCH; [ "$c" = clang++ ] && o=/tmp/cxx-$ARCH
	cat > "$o" <<EOF
#!/bin/sh
for a do shift; case "\$a" in --target=*|-march=*|-mfpu=*) ;; *) set -- "\$@" "\$a" ;; esac; done
exec $c --target=$T --sysroot=$SYSROOT $CPUFLAGS -fuse-ld=lld "\$@"
EOF
	chmod +x "$o"
done
export "$CCVAR=/tmp/cc-$ARCH"
export "$CXXVAR=/tmp/cxx-$ARCH"
export "$ARVAR=llvm-ar"
export "$LINKVAR=/tmp/cc-$ARCH"
export RUSTFLAGS
export CARGO_PROFILE_RELEASE_STRIP=false
export PKG_CONFIG_ALLOW_CROSS=1 PKG_CONFIG_SYSROOT_DIR=$SYSROOT
export PKG_CONFIG_LIBDIR=$SYSROOT/usr/lib/pkgconfig:$SYSROOT/usr/share/pkgconfig
# skia-bindings: the wrappers already carry target and sysroot
export SDKTARGETSYSROOT=$SYSROOT
export BINDGEN_EXTRA_CLANG_ARGS="--target=$T --sysroot=$SYSROOT"
cd "$(dirname "$0")/../shell"
cargo build --release --target "$TARGET" --no-default-features --features device-skia --bin cheip-shell
B="target/$TARGET/release/cheip-shell"
cp $B "$OUT"
[ "${3:-}" = strip ] && llvm-strip "$OUT"
file "$OUT"
