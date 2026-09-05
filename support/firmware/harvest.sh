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

rm -rf "$FW/ath11k" "$FW/qca" "$FW/qcom" "$FW/updates" "$FW/tachyon"
mkdir -p "$FW" "$OVERLAY/vendor"

# rdump creates the last path component itself and preserves symlinks.
# Take the whole Particle-specific tree, not just the Wi-Fi bits: stock
# boots the ADSP/CDSP (qcom/qcm6490/{adsp,cdsp}.mdt) and modem
# (tachyon/modem via updates/tachyon), loads the GENI QUP firmware, IPA,
# GPU (a660_*), video (vpu20_*) and camera blobs from here. On a working
# stock boot with our kernel these subsystems are up; keep the set
# identical until the Wi-Fi dependency is understood (see TODO.md).
#   /lib/firmware/updates   Particle overrides + symlinks into /vendor
#   /lib/firmware/qcom/qcm6490  remoteproc + GPU + QUP firmware
#   /lib/firmware/tachyon   modem firmware directory (symlinks)
debugfs -R "rdump /lib/firmware/updates $FW" "$IMG" >/dev/null
debugfs -R "rdump /lib/firmware/tachyon $FW" "$IMG" >/dev/null
# qcom/ also carries every other Qualcomm SoC (~230 MB); only qcm6490/ is ours
mkdir -p "$FW/qcom"
debugfs -R "rdump /lib/firmware/qcom/qcm6490 $FW/qcom" "$IMG" >/dev/null

# Wi-Fi firmware: the stock updates/ath11k/QCA6698AQ/hw2.1 entries are
# SYMLINKS into /vendor/wlan (amss20.bin, bdwlang.elf). That amss is an
# OLD build (WLAN.HSP.1.1.2-00906, 2024-08-22, fw_version 0x112b7fff);
# with it the radio probes and powers up but every scan returns zero BSS.
# The REAL files under /lib/firmware/ath11k/QCA6698AQ/hw2.1 are a newer
# build (WLAN.HSP.1.1-04604, 2025-02-17, fw_version 0x110891fc) and scan
# normally. Stock only escapes the broken /vendor amss by accident: its
# ath11k module probes before fstab mounts /vendor, so the updates/ symlink
# dangles and the loader falls through to the real files. Nerves mounts
# /vendor (via erlinit) before nerves_runtime autoloads ath11k, so the
# symlink resolves and the broken amss wins. Fix it deterministically:
# ship the real QCA6698AQ files (from /lib/firmware/ath11k, decompressed
# below) and drop updates/ath11k so nothing points wlan firmware at
# /vendor. BT (updates/qca -> /vendor/btfw) and the QUP/remoteproc blobs
# are unaffected.
mkdir -p "$FW/ath11k"
debugfs -R "rdump /lib/firmware/ath11k/QCA6698AQ $FW/ath11k" "$IMG" >/dev/null
rm -rf "$FW/updates/ath11k"
find "$FW" -type f -size 0 -delete

# board.bin (per-board calibration). The real files above ship a
# board-2.bin, but it has NO entry for this board (qmi-chip-id 18,
# subsystem-device 0108 -> "failed to fetch board data ... board-2.bin"),
# and ath11k then needs a single-board board.bin or it aborts with
# "failed to load board data file: -2" and the interface never comes up.
# The calibration is the NON-HLOS wlan/bdwlan[g].elf (not in this rootfs).
# Ship it as a real board.bin so there is no /vendor-mount timing
# dependency. Pass BOARD_BIN=<bdwlang.elf> (extract it from the stock
# NON-HLOS image's wlan/ dir with mtools; md5 ef28d009 for 1.2.24). The
# 2025 amss above (0x110891fc) plus this board.bin is the combination that
# actually scans; the /vendor amss20.bin (0x112b7fff) does not.
: "${BOARD_BIN:?set BOARD_BIN=<path to NON-HLOS wlan/bdwlang.elf>}"
for d in "$FW"/ath11k/*/hw*; do
    [ -d "$d" ] || continue
    cp "$BOARD_BIN" "$d/board.bin"
done
echo "board.bin from $BOARD_BIN ($(wc -c <"$BOARD_BIN") bytes)"

# Any regular file that is still zstd-compressed: ship it plain (the kernel
# is built with FW_LOADER_COMPRESS_ZSTD but reported ENOENT for .zst files
# on hardware)
if command -v zstd >/dev/null 2>&1; then
    find "$FW" -type f -name '*.zst' -exec zstd -q -d --rm {} \;
fi

echo "harvested into $FW:"
du -sh "$FW/updates" "$FW/qcom" "$FW/tachyon" 2>/dev/null | sed "s#$FW/#  #"
echo "  $(find "$FW" -type f | wc -l | tr -d ' ') files, $(find "$FW" -type l | wc -l | tr -d ' ') symlinks (into /vendor)"
echo "remember: /vendor must be mounted from core_nhlos_a (erlinit.config)"
