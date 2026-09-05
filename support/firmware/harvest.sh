#!/bin/sh
# Harvest the firmware lookup tree the Tachyon needs from a stock Particle
# Ubuntu rootfs image into this system's rootfs_overlay (gitignored — the
# blobs are Qualcomm/Particle-owned and for personal use only).
#
# How firmware is laid out on the stock image (Particle's tachyon-firmware
# package), and what Nerves does with it:
#
#   /lib/firmware/updates/    searched by the kernel BEFORE /lib/firmware/.
#     ath11k/QCA6698AQ/hw2.1/ {amss.bin,board.bin,m3.bin,regdb.bin} — SYMLINKS
#                             into /vendor/wlan/. board.bin is the Tachyon's
#                             own calibration; the generic board-2.bin under
#                             /lib/firmware/ath11k has no entry for this board
#                             (verified on hardware: "failed to fetch board
#                             data ... qmi-board-id=255", and with a generic
#                             entry forced in the radio stays at rx=0).
#     qca/                    Bluetooth firmware — symlinks into /vendor/btfw/
#     qupv3fw.elf             GENI QUP firmware, requested by that bare name
#     ...                     modem/DSP/GPU images — symlinks into /vendor/image/
#   /vendor                   the core_nhlos_a partition on UFS LUN 6 (vfat,
#                             "NON-HLOS": wlan/, btfw/, image/), mounted read-
#                             only by stock's fstab. It is already on every
#                             board and is never written by Nerves.
#
# So this script copies the updates/ tree with its symlinks intact, and the
# system mounts core_nhlos_a on /vendor via erlinit (see
# rootfs_overlay/etc/erlinit.config). No blob is duplicated into the rootfs
# and the firmware stays whatever the flashed NON-HLOS set is.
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

rm -rf "$FW/ath11k" "$FW/qca" "$FW/qcom" "$FW/updates"
mkdir -p "$FW/updates" "$OVERLAY/vendor"

# rdump creates the last path component itself and preserves symlinks
for d in ath11k qca; do
    debugfs -R "rdump /lib/firmware/updates/$d $FW/updates" "$IMG" >/dev/null
done
debugfs -R "dump /lib/firmware/updates/qupv3fw.elf $FW/updates/qupv3fw.elf" "$IMG" >/dev/null 2>&1 \
    || debugfs -R "dump /lib/firmware/qcom/qcm6490/qupv3fw.elf $FW/updates/qupv3fw.elf" "$IMG" >/dev/null
find "$FW" -type f -size 0 -delete

# Board-data override. The 1.2.x NON-HLOS points board.bin at
# /vendor/wlan/bdwlang.elf, and with that file the radio probes cleanly but
# never sees a single BSS; the 1.1.x packages pointed board.bin at
# /vendor/image/bdwlan.elf (md5 61231d6d…), which is what worked with this
# kernel. Pass that file (extracted from the 1.1.43 NON-HLOS.bin image/ dir
# with mtools) as BOARD_BIN=<path> to ship it as a real file instead of the
# symlink.
if [ -n "${BOARD_BIN:-}" ]; then
    for d in "$FW"/updates/ath11k/*/hw*; do
        [ -d "$d" ] || continue
        rm -f "$d/board.bin"; cp "$BOARD_BIN" "$d/board.bin"
    done
    echo "board.bin overridden from $BOARD_BIN"
fi

# Any regular file that is still zstd-compressed: ship it plain (the kernel
# is built with FW_LOADER_COMPRESS_ZSTD but reported ENOENT for .zst files
# on hardware)
if command -v zstd >/dev/null 2>&1; then
    find "$FW" -type f -name '*.zst' -exec zstd -q -d --rm {} \;
fi

echo "harvested into $FW/updates:"
find "$FW/updates" \( -type f -o -type l \) | sed "s#^$FW/updates/#  #" | sort | head -30
echo "  ... $(find "$FW/updates" -type f | wc -l | tr -d ' ') files, $(find "$FW/updates" -type l | wc -l | tr -d ' ') symlinks into /vendor"
echo "remember: /vendor must be mounted from core_nhlos_a (erlinit.config)"
