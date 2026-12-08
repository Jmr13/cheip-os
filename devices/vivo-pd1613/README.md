# Vivo Y55A (`vivo-pd1613`)

Vivo Y55A (PD1613), MSM8937 (Snapdragon 430, 4x Cortex-A53 up to 1.4 GHz),
2 GB RAM, Android 6.0.1, Funtouch OS 2.6.

- `qcom,msm-id = 0x126`, `qcom,board-id = 0x08 0x0d`
- Bootloader genuinely unlocked via `vivo_bsp unlock_vivo`
- `lk2nd-msm8952` sits in the first 512 KiB of the `boot` partition;
  Cheip OS rootfs goes to `userdata`
- The Vivo bootloader verifies a boot-image signature, so lk2nd must be
  signed with a self-signed RSA key/cert in Vivo's ASN.1 format
- `LK2ND_FORCE_FASTBOOT=1` so lk2nd enters fastboot directly instead of looping

## Install

Cheip OS replaces Android. Steps are in [`install.json`](install.json).
The short form:

1. Back up the phone (everything is erased).
2. Reboot to fastboot: Volume Down + Power through the reboot.
3. `fastboot flash boot lk2nd-signed.img` — signed lk2nd to boot.
4. `cat vivo-pd1613.img | adb shell -T "dd of=/dev/block/platform/7824900.sdhci/by-name/userdata bs=4M"` — Cheip OS to userdata.
5. Reboot.

Needs an unlocked bootloader and `fastboot` on the computer.

## What's here

- [`device.json`](device.json) — metadata, what works / what's missing.
- [`build.sh`](build.sh) — builds `lk2nd-msm8952.img` from upstream
  `msm8916-mainline/lk2nd` with the PD1613 device tree, the fastboot-fix
  patch, and `LK2ND_FORCE_FASTBOOT=1`; then signs it with
  `scripts/sign-lk2nd-vivo.py`.
- [`install.json`](install.json) — the install flow for the web installer.
- [`scripts/sign-lk2nd-vivo.py`](../scripts/sign-lk2nd-vivo.py) — signs an
  lk2nd image in Vivo's signature format (SHA-256 of image + AUTH_ATTR,
  RSA-PKCS#1v1.5, embedded self-signed cert).
- [`lk/msm8937-vivo-pd1613.dts`](../../lk/msm8937-vivo-pd1613.dts) — PD1613
  device tree for lk2nd.
- [`lk/aboot-fastboot-fix.patch`](../../lk/aboot-fastboot-fix.patch) — makes
  lk2nd goto fastboot when no OS is found, breaking the reboot loop.

## Status

Early port. lk2nd fastboot confirmed working (signed image passes Vivo's
boot verification, partitions are writable through lk2nd fastboot). Cheip OS
bring-up (kernel, rootfs, display, etc.) has not started.

Revert: flash the stock `boot.img` backup to the `boot` partition and
restore your Android backup, or flash a stock ROM from Vivo recovery.
