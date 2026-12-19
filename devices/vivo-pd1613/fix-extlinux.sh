#!/bin/sh
# Post-process the single-partition postmarketOS image for the Vivo Y55A.
#
# lk2nd mounts userdata with its own ext2 reader and boots
# /extlinux/extlinux.conf from the root. postmarketOS writes "fdtdir /" and
# copies every msm89x7 DTB there; make the boot line explicit for PD1613 and
# add the clocks/ regulators that mainline needs on this board.
#
# Usage: fix-extlinux.sh IMAGE
set -eu
IMG=$(readlink -f "$1")
DTB=msm8937-vivo-pd1613.dtb
CMDLINE="clk_ignore_unused pd_ignore_unused"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

debugfs -R "cat /extlinux/extlinux.conf" "$IMG" 2>/dev/null > "$TMP/ext.conf"
[ -s "$TMP/ext.conf" ] || { echo "no /extlinux/extlinux.conf in $IMG" >&2; exit 1; }
grep -q "^[[:space:]]*append " "$TMP/ext.conf" || { echo "no append line in extlinux.conf" >&2; exit 1; }

# The DTB is copied flat to the root of the boot filesystem by boot-deploy.
sed -i \
	-e "s|^\([[:space:]]*\)fdtdir .*|\1fdt /$DTB|" \
	-e "s|^\([[:space:]]*\)fdt .*|\1fdt /$DTB|" \
	-e "s|^\([[:space:]]*append \)|\1$CMDLINE |" \
	"$TMP/ext.conf"
grep -q "fdt /$DTB" "$TMP/ext.conf" || { echo "failed to set the PD1613 DTB" >&2; exit 1; }

debugfs -w -R "rm /extlinux/extlinux.conf" "$IMG" >/dev/null 2>&1 || true
debugfs -w -R "write $TMP/ext.conf /extlinux/extlinux.conf" "$IMG" >/dev/null
debugfs -R "cat /$DTB" "$IMG" > "$TMP/dtb.check" 2>/dev/null || true
[ -s "$TMP/dtb.check" ] || { echo "$DTB missing from $IMG" >&2; exit 1; }

# lk2nd's ext2 reader rejects extents, metadata checksums and most other
# ro_compat bits. Fail here instead of shipping an unbootable image.
FEATURES=$(dumpe2fs -h "$IMG" 2>/dev/null | grep '^Filesystem features:' || true)
case "$FEATURES" in
*extent*|*metadata_csum*|*64bit*|*flex_bg*|*huge_file*|*dir_nlink*|*extra_isize*)
	echo "root filesystem is not readable by lk2nd: $FEATURES" >&2
	exit 1
	;;
esac

echo "extlinux.conf for $IMG:"
debugfs -R "cat /extlinux/extlinux.conf" "$IMG" 2>/dev/null
