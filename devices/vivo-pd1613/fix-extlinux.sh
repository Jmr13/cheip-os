#!/bin/sh
# Post-process the postmarketOS image for the Vivo Y55A.
#
# lk2nd mounts userdata with its own ext2 reader and boots
# /extlinux/extlinux.conf from the root of that filesystem. postmarketOS
# (boot-deploy) instead installs extlinux.conf, the kernel, the initramfs and
# the DTBs under /boot/ of the root filesystem. So we must write a config at
# the root that points at those /boot/ files, and choose the PD1613 DTB.
#
# The exported image may be a raw single-partition filesystem (normal for
# pmbootstrap --single-partition) or a disk image with subpartitions; handle
# both.
#
# Usage: fix-extlinux.sh IMAGE
set -eu
IMG=$(readlink -f "$1")
DTB=msm8937-vivo-pd1613.dtb
CMDLINE="clk_ignore_unused pd_ignore_unused"
TMP=$(mktemp -d)

restore_image_permissions() {
	if [ "$(id -u)" -eq 0 ]; then
		chmod 0644 "$IMG" 2>/dev/null || true
	elif command -v sudo >/dev/null 2>&1; then
		sudo chmod 0644 "$IMG" 2>/dev/null || true
	fi
}
trap 'restore_image_permissions; rm -rf "$TMP"' EXIT

# pmbootstrap export may create the image as root-owned and mode 0600.
# debugfs needs a readable/writable image file for both reads and writes.
if [ ! -r "$IMG" ] || [ ! -w "$IMG" ]; then
	if [ "$(id -u)" -eq 0 ]; then
		chmod 0666 "$IMG"
	elif command -v sudo >/dev/null 2>&1; then
		sudo chmod 0666 "$IMG"
	else
		echo "cannot make exported image readable/writable: $IMG" >&2
		exit 1
	fi
fi

WORK="$IMG"
PART_START=""
PART_SIZE=""

is_ext_fs() {
	dumpe2fs -h "$1" >/dev/null 2>&1
}

# Locate the filesystem to edit. A raw single-partition image is already an
# ext filesystem; a disk image needs its partition(s) read out first.
if ! is_ext_fs "$IMG"; then
	PART_LINE=$(sfdisk -d "$IMG" 2>/dev/null | awk -F'[:=,]' '/start=/ && /size=/ {print; exit}' || true)
	if [ -z "$PART_LINE" ]; then
		echo "not an ext filesystem and no partition table in $IMG" >&2
		dumpe2fs -h "$IMG" 2>&1 | head -20 >&2 || true
		exit 1
	fi
	PART_START=$(echo "$PART_LINE" | sed -n 's/.*start=[[:space:]]*\([0-9][0-9]*\).*/\1/p')
	PART_SIZE=$(echo "$PART_LINE" | sed -n 's/.*size=[[:space:]]*\([0-9][0-9]*\).*/\1/p')
	[ -n "$PART_START" ] && [ -n "$PART_SIZE" ] || {
		echo "could not parse partition start/size from: $PART_LINE" >&2
		exit 1
	}
	dd if="$IMG" of="$TMP/boot" bs=512 skip="$PART_START" count="$PART_SIZE" status=none
	if ! is_ext_fs "$TMP/boot"; then
		echo "partition at sector $PART_START is not an ext filesystem" >&2
		sfdisk -d "$IMG" 2>/dev/null || true
		exit 1
	fi
	WORK="$TMP/boot"
fi

# Find extlinux.conf wherever boot-deploy put it (normally /boot/extlinux/
# on postmarketOS, or /extlinux/ on a lk2nd-native image).
find_conf() {
	for c in /extlinux/extlinux.conf /boot/extlinux/extlinux.conf; do
		if debugfs -R "cat $c" "$WORK" 2>/dev/null > "$TMP/ext.conf" && [ -s "$TMP/ext.conf" ]; then
			CONF="$c"
			case "$c" in
				/boot/*) PREFIX="/boot" ;;
				*) PREFIX="" ;;
			esac
			return 0
		fi
	done
	return 1
}

if find_conf; then
	:
else
	# No extlinux.conf at all: synthesize one from the boot files present
	# (kernel, initramfs, PD1613 DTB) so the image is still bootable.
	echo "no extlinux.conf in $IMG; generating one from /boot" >&2
	debugfs -R "ls -l /boot" "$WORK" 2>/dev/null > "$TMP/boot.ls" || true
	KERNEL=$(awk '{print $NF}' "$TMP/boot.ls" | grep '^vmlinuz-' | head -1 || true)
	INITRD=$(awk '{print $NF}' "$TMP/boot.ls" | grep '^initramfs-' | head -1 || true)
	[ -n "$KERNEL" ] || { echo "no /boot/vmlinuz-* in $IMG" >&2; cat "$TMP/boot.ls" >&2; exit 1; }
	cat > "$TMP/ext.conf" <<EOF
timeout 1
default pmOS
menu title boot prev kernel

label pmOS
	kernel /boot/$KERNEL
	fdt /boot/$DTB
EOF
	if [ -n "$INITRD" ]; then
		printf '\tinitrd /boot/%s\n' "$INITRD" >> "$TMP/ext.conf"
	fi
	printf '\tappend %s\n' "$CMDLINE" >> "$TMP/ext.conf"
	PREFIX="/boot"
fi

# Rewrite file paths to be relative to the root of userdata (where lk2nd
# mounts it), force the PD1613 DTB, and make sure the kernel cmdline has the
# clock/regulator overrides mainline needs on this board.
awk -v prefix="$PREFIX" -v dtb="$DTB" -v cmdline="$CMDLINE" '
	function fixpath(p,    s) {
		s = p
		if (s ~ /^[[:space:]]+/ || s ~ /[[:space:]]$/)
			gsub(/^[[:space:]]+|[[:space:]]+$/, "", s)
		if (prefix == "/boot" && s !~ /^\/boot\//)
			return "/boot" s
		return s
	}
	/^[[:space:]]*kernel[[:space:]]/ {
		print "\tkernel " fixpath($2)
		next
	}
	/^[[:space:]]*initrd[[:space:]]/ {
		print "\tinitrd " fixpath($2)
		next
	}
	/^[[:space:]]*fdt[[:space:]]/ || /^[[:space:]]*fdtdir[[:space:]]/ {
		print "\tfdt " (prefix == "/boot" ? "/boot/" : "/") dtb
		next
	}
	/^[[:space:]]*append[[:space:]]/ {
		sub(/^[[:space:]]*append[[:space:]]+/, "")
		if ($0 !~ cmdline)
			print "\tappend " cmdline " " $0
		else
			print "\tappend " $0
		next
	}
	{ print }
' "$TMP/ext.conf" > "$TMP/ext.conf.new"
mv "$TMP/ext.conf.new" "$TMP/ext.conf"

# Every file referenced by the config must exist at its exact path.
DTB_PATH="${PREFIX:+$PREFIX/}/$DTB"
debugfs -R "stat $DTB_PATH" "$WORK" >/dev/null 2>&1 || {
	echo "$DTB_PATH missing from $IMG" >&2
	debugfs -R "ls -l ${PREFIX:-/}" "$WORK" 2>/dev/null >&2 || true
	exit 1
}
for key in kernel initrd; do
	line=$(grep "^[[:space:]]*$key[[:space:]]" "$TMP/ext.conf" | head -1 || true)
	[ -n "$line" ] || continue
	set -- $line
	debugfs -R "stat $2" "$WORK" >/dev/null 2>&1 || {
		echo "$key file $2 missing from $IMG" >&2
		exit 1
	}
done

# lk2nd's ext2 reader rejects extents, metadata checksums and most other
# ro_compat bits. Fail here instead of shipping an unbootable image.
FEATURES=$(dumpe2fs -h "$WORK" 2>/dev/null | grep '^Filesystem features:' || true)
case "$FEATURES" in
*extent*|*metadata_csum*|*64bit*|*flex_bg*|*huge_file*|*dir_nlink*|*extra_isize*)
	echo "filesystem is not readable by lk2nd: $FEATURES" >&2
	exit 1
	;;
esac

# lk2nd reads /extlinux/extlinux.conf at the root of userdata.
debugfs -w -R "mkdir /extlinux" "$WORK" >/dev/null 2>&1 || true
debugfs -w -R "rm /extlinux/extlinux.conf" "$WORK" >/dev/null 2>&1 || true
debugfs -w -R "write $TMP/ext.conf /extlinux/extlinux.conf" "$WORK" >/dev/null
debugfs -R "cat /extlinux/extlinux.conf" "$WORK" 2>/dev/null > "$TMP/check.conf" || true
cmp -s "$TMP/ext.conf" "$TMP/check.conf" || {
	echo "failed to write /extlinux/extlinux.conf in $IMG" >&2
	exit 1
}

if [ -n "$PART_START" ]; then
	# Disk image with a partition table: write the edited partition back.
	dd if="$WORK" of="$IMG" bs=512 seek="$PART_START" conv=notrunc status=none
fi

echo "extlinux.conf for $IMG:"
debugfs -R "cat /extlinux/extlinux.conf" "$WORK" 2>/dev/null
