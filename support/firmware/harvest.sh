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
mkdir -p "$FW/ath11k" "$FW/qcom/qcm6490"

# ath11k identifies the Tachyon's chip as QCA6698AQ hw2.1 (seen in dmesg:
# "Direct firmware load for ath11k/QCA6698AQ/hw2.1/amss.bin"), the
# industrial variant of the WCN6855 named in the DTB. Take both, plus
# QCA2066 which the stock tree symlinks into.
for chip in QCA6698AQ WCN6855 QCA2066; do
    debugfs -R "rdump /lib/firmware/ath11k/$chip $FW/ath11k" "$IMG" >/dev/null
done
# ath11k only searches board-2.bin in the QCA6698AQ/hw2.1 directory, and the
# stock 1.2.x copy there has no entry for the Tachyon's radio
# (bus=pci,vendor=17cb,device=1103,subsystem-vendor=17cb,
# subsystem-device=0108,qmi-chip-id=18,qmi-board-id=255 — verified on
# hardware). The WCN6855/hw2.0 board-2.bin does carry that exact entry, so
# use it there.
cp "$FW/ath11k/WCN6855/hw2.0/board-2.bin.zst" "$FW/ath11k/QCA6698AQ/hw2.1/board-2.bin.zst"
# The stock QCA6698AQ dir also has no regdb.bin; ath11k treats it as
# optional, but give it the WCN6855 one so regulatory data is not left to
# whatever the board data defaults to.
cp "$FW/ath11k/WCN6855/hw2.0/regdb.bin.zst" "$FW/ath11k/QCA6698AQ/hw2.1/regdb.bin.zst"
debugfs -R "rdump /lib/firmware/qca $FW" "$IMG" >/dev/null
# Plain file if the image has it, else the zstd one (the kernel accepts both)
debugfs -R "dump /lib/firmware/qcom/qcm6490/qupv3fw.elf $FW/qcom/qcm6490/qupv3fw.elf" "$IMG" >/dev/null 2>&1 \
    || debugfs -R "dump /lib/firmware/qcom/qcm6490/qupv3fw.elf.zst $FW/qcom/qcm6490/qupv3fw.elf.zst" "$IMG" >/dev/null
find "$FW" -type f -size 0 -delete

# Ship the blobs uncompressed. The kernel is built with
# FW_LOADER_COMPRESS_ZSTD, yet on hardware mhi/ath11k reported ENOENT for
# amss.bin while amss.bin.zst was present (2026-09-05); plain files are
# what upstream linux-firmware ships anyway.
if command -v zstd >/dev/null 2>&1; then
    find "$FW" -type f -name '*.zst' -exec zstd -q -d --rm {} \;
else
    echo "zstd not found: leaving .zst files compressed" >&2
fi

echo "harvested into $FW:"
find "$FW" -type f | sed "s#^$FW/#  #" | sort | head -40
echo "  ... $(find "$FW" -type f | wc -l | tr -d ' ') files, $(du -sh "$FW" | cut -f1)"
