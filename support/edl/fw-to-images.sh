#!/bin/sh
# Turn a Nerves firmware (.fw from `mix firmware`) into the images dir that
# make-bundle.sh consumes, so a fresh board can be provisioned via EDL with
# exactly what `fwup -t complete` would have written:
#
#   Image, qcm6490-tachyon.dtb, rootfs.squashfs   taken from the .fw resources
#   uboot-env.bin                                  the env block AFTER fwup's
#                                                  complete task ran (so the
#                                                  a.nerves_fw_* metadata and
#                                                  provisioning variables are
#                                                  present — the raw resource
#                                                  inside the .fw lacks them,
#                                                  and later upgrades check
#                                                  them with
#                                                  require-uboot-variable)
#   u-boot-dtb.bin                                 from the system artifact
#
# Usage: fw-to-images.sh <firmware.fw> <u-boot-dtb.bin> <out-dir>
set -eu

FW=${1:?firmware.fw}
UBOOT=${2:?u-boot-dtb.bin}
OUT=${3:?output images dir}
HERE=$(cd "$(dirname "$0")" && pwd)

# 512-byte block offsets from fwup_include/fwup-common.conf
UBOOT_ENV_OFFSET=$(sed -n 's/^define(UBOOT_ENV_OFFSET, \([0-9]*\)).*/\1/p' "$HERE/../../fwup_include/fwup-common.conf")
UBOOT_ENV_COUNT=$(sed -n 's/^define(UBOOT_ENV_COUNT, \([0-9]*\)).*/\1/p' "$HERE/../../fwup_include/fwup-common.conf")
[ -n "$UBOOT_ENV_OFFSET" ] && [ -n "$UBOOT_ENV_COUNT" ] || { echo "could not read UBOOT_ENV_* from fwup-common.conf" >&2; exit 1; }

rm -rf "$OUT"; mkdir -p "$OUT"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

unzip -qo "$FW" 'data/*' -d "$TMP"
cp "$TMP/data/Image" "$OUT/Image"
cp "$TMP/data/tachyon.dtb" "$OUT/qcm6490-tachyon.dtb"
cp "$TMP/data/rootfs.img" "$OUT/rootfs.squashfs"
cp "$UBOOT" "$OUT/u-boot-dtb.bin"

# Apply the complete task to a sparse disk image and lift the env block out.
IMG="$TMP/disk.img"
truncate -s 116G "$IMG" 2>/dev/null || mkfile -n 116g "$IMG"
fwup -a -q -d "$IMG" -t complete -i "$FW"
dd if="$IMG" of="$OUT/uboot-env.bin" bs=512 skip="$UBOOT_ENV_OFFSET" count="$UBOOT_ENV_COUNT" 2>/dev/null

echo "images in $OUT:"
ls -la "$OUT" | awk 'NR>1 {print "  " $5, $9}'
echo "env metadata: $(strings "$OUT/uboot-env.bin" | grep -c '^a\.nerves_fw_') a.nerves_fw_* variables, uuid $(strings "$OUT/uboot-env.bin" | sed -n 's/^a.nerves_fw_uuid=//p')"
