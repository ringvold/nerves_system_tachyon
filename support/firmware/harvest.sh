#!/bin/sh
# Harvest the firmware blobs the Tachyon needs from a stock Particle Ubuntu
# rootfs image into this system's rootfs_overlay (gitignored — the blobs are
# Qualcomm/Particle-owned and for personal use only). Buildroot's
# linux-firmware package does not carry the Tachyon's set, and Particle's
# board data may be device specific, so the stock image is the source.
#
# What is taken, and why:
#   ath11k/WCN6855/hw2.0   Wi-Fi 6E over PCIe (the DTB's wifi@0 is
#                          qcom,wcn6855-wifi; the WCN6750 AHB node is disabled)
#   qca/                   Bluetooth (BT_QCA over the GENI UART)
#   qcom/qcm6490/qupv3fw*  GENI QUP firmware — the kernel asks for it for
#                          every I2C/SPI controller ("Direct firmware load for
#                          qupv3fw.elf failed" without it)
# Files stay zstd-compressed as shipped; the kernel is built with
# CONFIG_FW_LOADER_COMPRESS_ZSTD.
#
# The rootfs image is read with debugfs (no mounting, no root). Get it with
#   unzip <tachyon OS zip> rootfs.ext4          (1.2.x packages)
#
# Usage: harvest.sh <rootfs.ext4> [overlay-dir]
#   overlay-dir defaults to <repo>/rootfs_overlay
set -eu

IMG=${1:?stock rootfs.ext4}
HERE=$(cd "$(dirname "$0")" && pwd)
OVERLAY=${2:-$HERE/../../rootfs_overlay}
FW="$OVERLAY/lib/firmware"

command -v debugfs >/dev/null 2>&1 || { echo "debugfs (e2fsprogs) is required" >&2; exit 1; }

rm -rf "$FW/ath11k" "$FW/qca" "$FW/qcom"
# rdump creates the last path component itself, so only make the parents
mkdir -p "$FW/ath11k/WCN6855" "$FW/qcom/qcm6490"

debugfs -R "rdump /lib/firmware/ath11k/WCN6855/hw2.0 $FW/ath11k/WCN6855" "$IMG" >/dev/null
debugfs -R "rdump /lib/firmware/qca $FW" "$IMG" >/dev/null
# Plain file if the image has it, else the zstd one (the kernel accepts both)
debugfs -R "dump /lib/firmware/qcom/qcm6490/qupv3fw.elf $FW/qcom/qcm6490/qupv3fw.elf" "$IMG" >/dev/null 2>&1 \
    || debugfs -R "dump /lib/firmware/qcom/qcm6490/qupv3fw.elf.zst $FW/qcom/qcm6490/qupv3fw.elf.zst" "$IMG" >/dev/null
find "$FW" -type f -size 0 -delete

echo "harvested into $FW:"
find "$FW" -type f | sed "s#^$FW/#  #" | sort | head -40
echo "  ... $(find "$FW" -type f | wc -l | tr -d ' ') files, $(du -sh "$FW" | cut -f1)"
