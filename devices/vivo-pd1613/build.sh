#!/bin/sh
# Build lk2nd for the vivo Y55A (PD1613, MSM8937). Called by the release
# device matrix.
#
# Inputs:
#   CHEIP_OUT          directory to write artifacts into. Defaults to
#                      <repo root>/boot-vivo-pd1613/ when unset.
#   TOOLCHAIN_PREFIX   ARM toolchain prefix. Defaults to arm-none-eabi-.
#   LK2ND_FORCE_FASTBOOT  Set to 0 to let lk2nd boot Cheip OS from userdata.
#                      Defaults to 1 (fastboot only, for lk2nd bring-up).
#
# Expects gcc-arm-none-eabi, device-tree-compiler, git, python3 and
# pyelftools on PATH.
#
# Output:
#   $CHEIP_OUT/lk2nd-msm8952.img   unsigned lk2nd boot image (512 KiB region)
#   $CHEIP_OUT/lk2nd-signed.img    Vivo-signed lk2nd, ready to flash to boot
#
# Notes:
#   - Upstream msm8916-mainline/lk2nd carries the msm8952 project target.
#   - lk/msm8937-vivo-pd1613.dts is the PD1613 device tree (msm-id 0x126,
#     board-id 0x08 0x0d).
#   - lk/aboot-fastboot-fix.patch makes lk2nd goto fastboot after lk2nd_boot()
#     finds no OS, instead of re-loading itself from offset 0 (infinite loop).
#   - LK2ND_FORCE_FASTBOOT=1 skips the normal boot path entirely. Set it to 0
#     for the release image: lk2nd then boots extlinux from userdata, and goes
#     back to fastboot if no OS is found (aboot-fastboot-fix.patch).
##   - The Vivo bootloader verifies a boot-image signature. scripts/sign-lk2nd-vivo.py
#     signs the lk2nd image with a self-signed RSA key/cert in Vivo's ASN.1
#     format (SHA-256 of image + AUTH_ATTR, embedded cert).
#   - The boot partition is 64 MiB; lk2nd occupies the first 512 KiB, the
#     rest stays available for a boot image at the 512 KiB offset.
set -eu

DEVICE_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$DEVICE_DIR/../.." && pwd)"
CHEIP_OUT="${CHEIP_OUT:-$REPO_ROOT/boot-vivo-pd1613}"
TOOLCHAIN_PREFIX="${TOOLCHAIN_PREFIX:-arm-none-eabi-}"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

git clone --depth 1 https://github.com/msm8916-mainline/lk2nd "$WORK/lk2nd"
cd "$WORK/lk2nd"

# Device tree for the vivo Y55A (MSM8937, board-id 0x08 0x0d)
cp "$REPO_ROOT/lk/msm8937-vivo-pd1613.dts" \
   lk2nd/device/dts/msm8952/msm8937-vivo-pd1613.dts

# Cheip fastboot/SD helpers (best effort; the msm8952 build works without them)
git apply "$REPO_ROOT/lk/cheip-sd.patch" || true

# Fix: after lk2nd_boot() finds no OS, go to fastboot instead of re-loading
# lk2nd from the boot partition (which loops forever).
git apply "$REPO_ROOT/lk/aboot-fastboot-fix.patch"

make TOOLCHAIN_PREFIX="$TOOLCHAIN_PREFIX" lk2nd-msm8952 \
    LK2ND_ADTBS="msm8937-vivo-pd1613.dtb" \
    LK2ND_QCDTBS="msm8937-vivo-pd1613.dtb" \
    LK2ND_FORCE_FASTBOOT="${LK2ND_FORCE_FASTBOOT:-1}" \
    -j"$(nproc)"

mkdir -p "$CHEIP_OUT"
cp build-lk2nd-msm8952/lk2nd.img "$CHEIP_OUT/lk2nd-msm8952.img"

# Sign with a self-signed RSA key/cert in Vivo's signature format.
python3 "$REPO_ROOT/scripts/sign-lk2nd-vivo.py" \
    "$CHEIP_OUT/lk2nd-msm8952.img" \
    "$CHEIP_OUT/lk2nd-signed.img" \
    "$CHEIP_OUT/lk2nd-signing-key.pem" \
    "$CHEIP_OUT/lk2nd-signing-cert.der"

echo "Built:"
ls -lh "$CHEIP_OUT"
