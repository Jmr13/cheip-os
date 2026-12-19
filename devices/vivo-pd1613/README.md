# Vivo Y55A (`vivo-pd1613`)

Vivo Y55A (PD1613), MSM8937 (Snapdragon 430, 8x Cortex-A53 up to 1.4 GHz),
2 GB RAM, Android 6.0.1, Funtouch OS 2.6.

- `qcom,msm-id = 0x126`, `qcom,board-id = 0x08 0x0d`
- Bootloader genuinely unlocked via `vivo_bsp unlock_vivo`
- `lk2nd-msm8952` sits in the first 512 KiB of the `boot` partition;
  Cheip OS rootfs goes to `userdata`
- The Vivo bootloader verifies a boot-image signature, so lk2nd must be
  signed with a self-signed RSA key/cert in Vivo's ASN.1 format
- `LK2ND_FORCE_FASTBOOT=1` for lk2nd-only bring-up; the Cheip OS image build
  uses `LK2ND_FORCE_FASTBOOT=0` so lk2nd boots extlinux from `userdata` and
  only falls back to fastboot when no OS is found

## Install

Cheip OS replaces Android. Steps are in [`install.json`](install.json).
The short form:

1. Back up the phone (everything is erased).
2. Reboot to fastboot: Volume Down + Power through the reboot.
3. `fastboot flash boot lk2nd-signed.img` — signed lk2nd to boot.
4. `cat vivo-pd1613.img | adb shell -T "dd of=/dev/block/platform/7824900.sdhci/by-name/userdata bs=4M"` — Cheip OS to userdata.
5. Reboot.

Needs an unlocked bootloader and `fastboot` on the computer.

## Kernel and device tree

MSM8937 support is upstream: the GCC driver landed in Linux 6.18 and
`msm8937.dtsi` / `pm8937.dtsi` / `pmi8950.dtsi` in 6.19. postmarketOS ships
that as `linux-postmarketos-qcom-msm89x7` (7.1.3) under the generic
`qcom-msm89x7` device package.

[`kernel/msm8937-vivo-pd1613.dts`](kernel/msm8937-vivo-pd1613.dts) is the
board device tree. It only adds what is specific to this phone on top of the
upstream DTSIs:

- board compatible, `qcom,msm-id` / `qcom,board-id`, `mmc0` alias
- eMMC (`sdhc_1`): `vmmc = pm8937_l8` (2.85-2.90 V),
  `vqmmc = pm8937_l5` (1.80 V)
- Volume Up on TLMM GPIO 91 (active low), Volume Down on PM8937 RESIN
- a simple framebuffer for the stock `0x90000000` splash region, replaced by
  lk2nd when booting with `lk2nd.pass-simplefb`
- the NT35521S DSI panel, WLED backlight and Goodix touch controller
- USB 2.0 OTG, the PMI8950 charger/fuel gauge and the 2650 mAh battery
- the WCN3620 Wi-Fi/Bluetooth core, its regulators and firmware paths

How to compile it in a kernel tree, and how to check it with just `cpp` and
`dtc`, is in [`kernel/README.md`](kernel/README.md). It compiles cleanly
against `msm89x7-mainline/linux` `v7.1.3-r1`.

The former `kernel-patches/` folder (hand-written GCC, pinctrl and clock/reset
bindings) was removed. Upstream now provides those drivers and bindings, with
the correct SDCC1 register offsets and clock/reset IDs.

## What's here

- [`device.json`](device.json) — metadata, what works / what's missing.
- [`build.sh`](build.sh) — builds `lk2nd-msm8952.img` from upstream
  `msm8916-mainline/lk2nd` with the PD1613 device tree and the fastboot-fix
  patch, then signs it with `scripts/sign-lk2nd-vivo.py`. Defaults to
  `LK2ND_FORCE_FASTBOOT=1`; set it to `0` for an image that boots Cheip OS.
- [`prepare-build.py`](prepare-build.py) — adds the board DTS + panel patch to
  the pmaports kernel package and makes mkfs.ext4 produce a root filesystem
  lk2nd's ext2 reader can mount (no extents or metadata checksums).
- [`fix-extlinux.sh`](fix-extlinux.sh) — points the generated extlinux.conf at
  the PD1613 DTB and adds the bring-up kernel arguments.
- [`.github/workflows/release-vivo-pd1613.yml`](../../.github/workflows/release-vivo-pd1613.yml)
  — the aarch64 build: shell, lk2nd, kernel, image and `aarch64/` OTA repo.
- [`install.json`](install.json) — the install flow for the web installer.
- [`kernel/`](kernel/) — mainline board DTS and build notes.
- [`scripts/sign-lk2nd-vivo.py`](../scripts/sign-lk2nd-vivo.py) — signs an
  lk2nd image in Vivo's signature format (SHA-256 of image + AUTH_ATTR,
  RSA-PKCS#1v1.5, embedded self-signed cert).
- [`lk/msm8937-vivo-pd1613.dts`](../../lk/msm8937-vivo-pd1613.dts) — PD1613
  device tree for lk2nd.
- [`lk/aboot-fastboot-fix.patch`](../../lk/aboot-fastboot-fix.patch) — makes
  lk2nd goto fastboot when no OS is found, breaking the reboot loop.

## Status

Early port. lk2nd fastboot is confirmed working (the signed image passes
Vivo's boot verification and partitions are writable through lk2nd
fastboot). No Cheip OS boot yet, and nothing below has been exercised on
real hardware.

The board DTS now describes the display (NT35521S DSI panel + PMI8950 WLED
backlight), touch (Goodix GT911-compatible on BLSP2 I2C), USB 2.0 OTG,
battery/charging (PMI8950 SMB charger + fuel gauge) and the WCN3620
Wi-Fi/Bluetooth core. Kernel build notes and the full device list are in
[`kernel/README.md`](kernel/README.md).

The aarch64 build is wired up in
`release-vivo-pd1613.yml` (tag push or `workflow_dispatch`): it cross-compiles
the shell with Skia, patches the pmaports kernel with the DTS and panel
driver, builds a single-partition image for `userdata` and publishes it as
`dist-vivo-pd1613.img.xz` together with `lk2nd-signed.img`. Only tag builds
publish the signed `aarch64/` OTA repository. Nothing has been built or
flashed yet.

Next steps:

1. Run the aarch64 workflow and check the image (kernel package, DTB,
   extlinux.conf, lk2nd signature).
2. With permission, flash the signed lk2nd and the image; check the display,
   touch, USB networking and charging.
3. Test Wi-Fi and Bluetooth. The `modem` and `persist` partitions already
   hold the WCNSS firmware and NV calibration, so `msm-firmware-loader`
   should provide them without extra rootfs blobs.
4. Then the rest in the usual order: GPU, audio, sensors, modem, deep sleep.

Revert: flash the stock `boot.img` backup to the `boot` partition and
restore your Android backup, or flash a stock ROM from Vivo recovery.
