# Kernel / device tree

`msm8937-vivo-pd1613.dts` is the mainline board device tree. It includes the
upstream `msm8937.dtsi`, `pm8937.dtsi` and `pmi8950.dtsi`; only PD1613 data
(compatible, board IDs, eMMC regulators, keys, simple framebuffer) lives here.

Needs Linux **6.19 or newer**: that is the first release with
`arch/arm64/boot/dts/qcom/msm8937.dtsi`. postmarketOS ships it as
`linux-postmarketos-qcom-msm89x7` (7.1.3) in the generic `qcom-msm89x7`
device package.

## Try it in a kernel tree

```sh
KERNEL=~/linux-msm89x7            # e.g. msm89x7-mainline/linux v7.1.3-r1
cp devices/vivo-pd1613/kernel/msm8937-vivo-pd1613.dts \
   "$KERNEL/arch/arm64/boot/dts/qcom/"
echo 'dtb-$(CONFIG_ARCH_QCOM) += msm8937-vivo-pd1613.dtb' \
   >> "$KERNEL/arch/arm64/boot/dts/qcom/Makefile"
make -C "$KERNEL" ARCH=arm64 LLVM=1 qcom/msm8937-vivo-pd1613.dtb
```

The DTB lands in `arch/arm64/boot/dts/qcom/`. With pmbootstrap, build the
`linux-postmarketos-qcom-msm89x7` package and add the DTS + Makefile line to
its kernel tree before compiling.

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
