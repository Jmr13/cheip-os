# Kernel / device tree

`msm8937-vivo-pd1613.dts` is the mainline board device tree. It includes the
upstream `msm8937.dtsi`, `pm8937.dtsi` and `pmi8950.dtsi`; only PD1613 data
(compatible, board IDs, regulators, keys, simple framebuffer, DSI panel,
WLED backlight, touch, USB, the PMI8950 charger, the battery and the WCN3620
Wi-Fi/BT core) lives here.

Needs Linux **6.19 or newer**: that is the first release with
`arch/arm64/boot/dts/qcom/msm8937.dtsi`. postmarketOS ships it as
`linux-postmarketos-qcom-msm89x7` (7.1.3) in the generic `qcom-msm89x7`
device package.

## Patches

| Patch | What it adds |
| --- | --- |
| `0001-drm-panel-add-vivo-pd1613-nt35521s-boe.patch` | BOE NT35521S 720p video-mode panel driver, wired into `drivers/gpu/drm/panel/msm89x7-generated` (Kconfig + Makefile). |

The driver is a cleaned-up output of
[linux-mdss-dsi-panel-driver-generator](https://github.com/z3ntu/linux-mdss-dsi-panel-driver-generator)
using the mainline msm89x7 API (`devm_drm_panel_alloc`,
`mipi_dsi_*_multi`, `prepare_prev_first`, `drm_panel_of_backlight`).

## Try it in a kernel tree

```sh
KERNEL=~/linux-msm89x7            # e.g. msm89x7-mainline/linux v7.1.3-r1
cp devices/vivo-pd1613/kernel/msm8937-vivo-pd1613.dts \
   "$KERNEL/arch/arm64/boot/dts/qcom/"
echo 'dtb-$(CONFIG_ARCH_QCOM) += msm8937-vivo-pd1613.dtb' \
   >> "$KERNEL/arch/arm64/boot/dts/qcom/Makefile"
git -C "$KERNEL" apply \
   "$PWD"/devices/vivo-pd1613/kernel/0001-*.patch
make -C "$KERNEL" ARCH=arm64 LLVM=1 qcom/msm8937-vivo-pd1613.dtb
```

The DTB lands in `arch/arm64/boot/dts/qcom/`. With pmbootstrap, build the
`linux-postmarketos-qcom-msm89x7` package and add the DTS, the Makefile line
and the panel patch to its kernel tree before compiling. The release workflow
does this with `../prepare-build.py`; it also keeps the root filesystem
readable by lk2nd's ext2 driver.

## Validate without a toolchain

Only `cpp` and `dtc` are needed for a syntax/merge check:

```sh
cpp -nostdinc -undef -D__DTS__ -x assembler-with-cpp \
    -I "$KERNEL/include" -I "$KERNEL/include/uapi" \
    -I "$KERNEL/arch/arm64/boot/dts/qcom" \
    devices/vivo-pd1613/kernel/msm8937-vivo-pd1613.dts -o /tmp/vivo.i
dtc -I dts -O dtb -o /tmp/vivo.dtb /tmp/vivo.i
```

Warnings that point inside `msm8937.dtsi`, `pm8937.dtsi` or `pmi8950.dtsi`
come from upstream and are expected.

## Notes

- `mmc0` aliases `sdhc_1`. The stock DTB and this file agree on
  `vmmc = pm8937_l8` (2.85-2.90 V) and `vqmmc = pm8937_l5` (1.80 V).
- Volume Up is TLMM GPIO 91 (active low); Volume Down is the PM8937 RESIN
  key, as on the other mainline MSM8937 boards.
- The splash framebuffer at `0x90000000` is a fallback. lk2nd rewrites the
  node and reserves its own memory when booted with
  `lk2nd.pass-simplefb` (add `relocate,xrgb8888` if needed).
- The old hand-written GCC/pinctrl/binding patches lived in `kernel-patches/`
  and were removed: Linux 6.18 added the GCC MSM8937 driver and 6.19 the
  DTSI, so upstream now provides them.

### Display

- Panel: BOE NT35521S, 720x1280, 3 DSI lanes, RGB888, burst video mode,
  60 Hz, 65x115 mm. Reset is TLMM GPIO 60 (active low); the stock sequence
  is high/low/high with 5/5/20 ms delays.
- `&mdss_dsi0` uses `vdda = pm8937_l2` (1.2 V PLL) and
  `vddio = pm8937_l6` (1.8 V). The panel itself takes `vdd = pm8937_l17`
  (2.85 V), `vddio = pm8937_l6`, and `vsp`/`vsn` from the PMI8950
  LAB/IBB regulators.
- Backlight is the PMI8950 WLED: 2 strings, 20 mA, 29.5 V OVP, CABC on.

### Touch

- Goodix GT970 at I²C address `0x14` on BLSP2 QUP2 at 400 kHz. Reset is
  TLMM GPIO 64 (active high, pulsed low by the driver during reset), the
  interrupt line is GPIO 65.
- The stock tree calls the bus `i2c_6`, which is BLSP2 QUP2. Upstream
  `msm8937.dtsi` only describes that QUP as SPI (`blsp2_spi2`), so the board
  DTS adds an `i2c@7af6000` node and leaves the SPI node disabled.
- The node is described as `goodix,gt911` because that is the closest
  documented compatible and the vendor configuration block is the 186-byte
  GT911 format. The driver still selects its register layout from the chip
  ID reported over I²C; if the GT970 reports `"970"`, add a `"970"` entry to
  `goodix_chip_ids[]` so it uses `gt911_chip_data` instead of falling back
  to the 240-byte GT9x layout.
- `AVDD28` is a fixed 2.8 V rail gated by TLMM GPIO 21 (the vendor's
  `goodix,vdd-gpio`); `VDDIO` is `pm8937_l6`.

### USB

- USB 2.0 high-speed through the internal 28nm femtophy (`&usb_hs_phy`) and
  the ChipIdea controller (`&usb`). PHY rails: `vdd = pm8937_l2` (1.2 V),
  `vdda1p8 = pm8937_l7` (1.8 V), `vdda3p3 = pm8937_l13` (3.075 V).
- The port runs in OTG mode. Role and VBUS detection come from the PMI8950
  SMB charger (`extcon = <&pmi8950_smbcharger>, <&pmi8950_smbcharger>`,
  `vbus-supply = <&otg_vbus>`), so host mode and gadget mode (adb, USB
  networking) work from the same cable.
- The stock tree biases the USB ID net high on TLMM GPIO 45 (pinctrl group
  `usb-id-pin`) so the charger can tell a grounded OTG adapter from a
  charger; the board DTS keeps that bias. The vendor also has a
  `bbk,usbsel-gpio` (GPIO 66) USB path switch that is not modelled yet; if
  the port never enumerates on hardware, check that first.
- Needs `CONFIG_USB_CHIPIDEA_MSM`, `CONFIG_PHY_QCOM_USB_HS_28NM`,
  `CONFIG_CHARGER_QCOM_SMBCHG` and `CONFIG_USB_ROLE_SWITCH`; all are already
  `=y` in the postmarketOS msm89x7 kernel config.

### Battery and charging

- The stock PD1613 uses one 2650 mAh pack (ATL or LG, same profile). It is
  described as a `simple-battery` with the vendor values: 4.38 V float,
  3.4 V cutoff, 1.6 A maximum charge current and 180 mA termination.
- `&pmi8950_smbcharger` (switch-mode charger) and `&pmi8950_fg` (fuel gauge)
  consume that node through `monitored-battery = <&battery>`; the gauge also
  takes `power-supplies = <&pmi8950_smbcharger>`.
- Needs `CONFIG_CHARGER_QCOM_SMBCHG` and `CONFIG_BATTERY_PMI8994_FG` (both
  `=y` in the postmarketOS config). Charging is bounded by the charger's
  float voltage and current limit, so the missing vendor FG calibration blob
  only makes the reported state-of-charge approximate; it does not affect
  charge safety.
- `dr_mode = "otg"` and the `otg_vbus` regulator depend on this charger, so
  USB and charging are enabled together.

### Wi-Fi and Bluetooth

- Both radios live in the WCN3620 (802.11 b/g/n, 2.4 GHz only, plus
  Bluetooth) driven by the Pronto v3 WCNSS core. The stock PD1613 tree omits
  `qcom,has-48mhz-xo`, so IRIS runs from the 19.2 MHz crystal; that is
  exactly what `qcom,wcn3620` expects (`use_48mhz_xo = false`), unlike
  `qcom,wcn3660b`.
- Rails, straight from the stock DTB: `vddpx = pm8937_l5` (1.8 V),
  `vddxo = pm8937_l7` (1.8 V), `vddrfa = pm8937_l19` (1.225-1.35 V, 1.3 V
  requested), `vddpa = pm8937_l9` (3.0-3.3 V, 3.3 V requested) and
  `vdddig = pm8937_l5`. The firmware runs from the 7 MiB `wcnss_mem`
  reserved region, with CX/MX votes through `&rpmpd`.
- The 5-wire WLAN bus is TLMM GPIO 76-80. Upstream `wcnss_pin_a` already
  matches the stock pinmux (drive strength 6, pull-up), so the board adds
  nothing there.
- **Firmware.** The signed `wcnss.mdt` / `wcnss.b*` blobs are already on the
  phone, in the `modem` partition; the per-device calibration file
  `WCNSS_qcom_wlan_nv.bin` is in `persist`. postmarketOS'
  `msm-firmware-loader` mounts both at boot, exposes the blobs under
  `/run/msm-firmware-loader/target`, and creates the
  `qcom/msm8937/vivo/pd1613/...` prefix used by the `firmware-name`
  properties above as a symlink to it. No Qualcomm blob has to be shipped in
  the rootfs.
- **Addresses.** lk2nd derives a Wi-Fi MAC and a Bluetooth BD address from the
  device serial number and patches `local-mac-address` / `local-bd-address`
  into the DT when it boots the mainline kernel. The all-zero values in the
  board DTS are placeholders in the expected byte order.
- Needs `CONFIG_QCOM_WCNSS_PIL`, `CONFIG_QCOM_WCNSS_CTRL`, `CONFIG_WCN36XX`,
  `CONFIG_BT_QCOMSMD` (selects `CONFIG_BT_QCA`), `CONFIG_QCOM_SMD_RPM`,
  `CONFIG_QCOM_SMEM`, `CONFIG_QCOM_SMP2P` and `CONFIG_QCOM_RPMPD`; the
  postmarketOS msm89x7 config already has them as `=y` or `=m`.
- The stock `WCNSS_qcom_cfg.ini` is only read by the vendor prima driver.
  Mainline `wcn36xx` has its own configuration and does not need it.
