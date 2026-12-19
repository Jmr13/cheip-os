#!/usr/bin/env python3
"""Prepare the aarch64 image build for the Vivo Y55A (PD1613).

Usage: prepare-build.py APORTS PMBOOTSTRAP VERSION

Two things are needed on top of a plain postmarketOS qcom-msm89x7 build:

* linux-postmarketos-qcom-msm89x7 gets the PD1613 board DTS and the BOE
  NT35521S panel driver, with a new pkgrel so apk upgrades the kernel over
  the air. The config symbol is enabled explicitly (the generic config only
  has the msm89x7-generated umbrella symbol).
* postmarketOS builds a single root filesystem for userdata. lk2nd reads
  /extlinux/extlinux.conf from it with its ext2 driver, which understands
  neither extents nor metadata checksums. mkfs.ext4 must therefore leave
  those features (and the other ro_compat bits it rejects) off.
"""
import hashlib
import re
import shutil
import sys
from pathlib import Path

DTS = "msm8937-vivo-pd1613.dts"
PANEL_PATCH = "0001-drm-panel-add-vivo-pd1613-nt35521s-boe.patch"
PANEL_CONFIG = "CONFIG_DRM_PANEL_VIVO_PD1613_NT35521S_BOE=m"


def patch_kernel(aports: Path, device: Path, version: str) -> None:
    candidates = sorted(aports.glob("device/*/linux-postmarketos-qcom-msm89x7"))
    if not candidates:
        raise SystemExit("linux-postmarketos-qcom-msm89x7 not found in pmaports")
    kdir = candidates[0]
    apkbuild = kdir / "APKBUILD"
    for name in (PANEL_PATCH, DTS):
        shutil.copy2(device / "kernel" / name, kdir / name)

    s = apkbuild.read_text()
    names = (PANEL_PATCH, DTS)
    s, n = re.subn(
        r'^source="',
        'source="\n' + "".join("\t" + name + "\n" for name in names),
        s,
        count=1,
        flags=re.M,
    )
    if n != 1:
        raise SystemExit("kernel APKBUILD: no source= block")

    sums = "".join(
        hashlib.sha512((kdir / name).read_bytes()).hexdigest() + "  " + name + "\n"
        for name in names
    )
    s, n = re.subn(r'^sha512sums="', 'sha512sums="\n' + sums.rstrip("\n"), s, count=1, flags=re.M)
    if n != 1:
        raise SystemExit("kernel APKBUILD: no sha512sums= block")

    parts = version.lstrip("v").split(".")
    bump = (
        int(parts[1]) * 1000 + int(parts[2])
        if len(parts) == 3 and parts[1].isdigit() and parts[2].isdigit()
        else 100
    )
    s, n = re.subn(
        r"^pkgrel=(\d+)",
        lambda m: "pkgrel=%d" % (int(m.group(1)) + bump),
        s,
        count=1,
        flags=re.M,
    )
    if n != 1:
        raise SystemExit("kernel APKBUILD: no pkgrel=")

    # After the generic config is copied in: add the driver, the DTS and its
    # Makefile entry, then let olddefconfig resolve all dependencies.
    hook = (
        '\tpatch -N -p1 -i "$srcdir"/' + PANEL_PATCH + " || true\n"
        + '\tcp "$srcdir"/' + DTS + " arch/arm64/boot/dts/qcom/\n"
        + "\tgrep -q 'msm8937-vivo-pd1613.dtb' arch/arm64/boot/dts/qcom/Makefile || "
        + "echo 'dtb-$(CONFIG_ARCH_QCOM) += msm8937-vivo-pd1613.dtb' "
        + ">> arch/arm64/boot/dts/qcom/Makefile\n"
        + "\techo '" + PANEL_CONFIG + "' >> .config\n"
        + '\tmake ARCH="$_carch" LLVM=1 olddefconfig\n'
        + "\tgrep -q '" + PANEL_CONFIG + "' .config\n"
    )
    anchor = '\tcp "$srcdir/config-$_flavor.$arch" .config\n'
    s, n = re.subn(re.escape(anchor), lambda m: m.group(0) + hook, s, count=1)
    if n != 1:
        raise SystemExit("kernel APKBUILD: no config copy in prepare()")

    apkbuild.write_text(s)
    print(f"kernel aport: {kdir} (pkgrel bump +{bump})")


def patch_mkfs(pmbootstrap: Path) -> None:
    fmt = pmbootstrap / "pmb/install/format.py"
    s = fmt.read_text()
    old = 'mkfs_args = ["mkfs.ext4", *category_opts, "-F", "-q", "-L", label]'
    new = (
        'mkfs_args = ["mkfs.ext4", *category_opts, "-O", '
        '"^extent,^64bit,^metadata_csum,^flex_bg,^huge_file,^dir_nlink,^extra_isize", '
        '"-F", "-q", "-L", label]'
    )
    if old not in s:
        raise SystemExit("pmbootstrap format.py: mkfs.ext4 line not found")
    fmt.write_text(s.replace(old, new, 1))
    print("pmbootstrap: mkfs.ext4 produces a filesystem lk2nd can read")


def main() -> None:
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    device = Path(__file__).resolve().parent
    patch_kernel(Path(sys.argv[1]), device, sys.argv[3])
    patch_mkfs(Path(sys.argv[2]))


if __name__ == "__main__":
    main()
