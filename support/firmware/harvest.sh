#!/bin/sh
# Harvest the firmware the Tachyon needs from a stock Particle Ubuntu image
# into this system's rootfs_overlay. The blobs are Qualcomm/Particle-owned
# (personal use only). Two sets come out:
#
#   COMMITTED (small, in git — what Wi-Fi/BT/the app actually use):
#     ath11k/QCA6698AQ/hw2.1/{amss.bin,board.bin,board-2.bin,m3.bin}
#         The 2025 amss (WLAN.HSP.1.1-04604, fw_version 0x110891fc) plus a
#         single-board board.bin (the NON-HLOS wlan/bdwlang.elf) — this is
#         the combination that scans. Do NOT use the /vendor amss20.bin
#         (2024, 0x112b7fff): the radio powers up but every scan returns
#         zero BSS. And board-2.bin has no entry for this unit, so without
#         board.bin ath11k aborts ("failed to load board data file: -2")
#         and wlan0 disappears.
#     updates/qca/            Bluetooth firmware — symlinks into /vendor/btfw
#     updates/qupv3fw.elf     GENI QUP firmware, built into the kernel
#                             (CONFIG_EXTRA_FIRMWARE) and used by I2C
#
#     tachyon/modem           link to the modem firmware on the board (/vendor)
#
#   NOT IN GIT (heavy, ~90 MB), written to <repo>/firmware_extra and copied
#   into the image by post-build.sh when present. Cellular data needs the
#   IPA firmware and battery data the ADSP firmware from this set:
#     qcom/qcm6490/           ADSP/CDSP/IPA/GPU/Venus firmware
#     updates/                ADSP/CDSP/IPA/camera/security images
#   It lives outside rootfs_overlay so that having it does not change the
#   Nerves artifact checksum of the system.
#
# Why the /vendor split matters: /vendor is the core_nhlos_a partition on
# UFS LUN 6 (vfat: wlan/, btfw/, modem/), already on every board and mounted
# read-only by erlinit (see rootfs_overlay/etc/erlinit.config). The board's
# own Wi-Fi calibration lives there as wlan/bdwlang.elf. Stock resolves most
# firmware through /lib/firmware/updates symlinks into /vendor, but its amss
# symlink points at the OLD build; stock only works because its ath11k probes
# before /vendor is mounted and falls through to the real 2025 files. Nerves
# mounts /vendor before autoloading ath11k, so we must ship the real amss and
# a real board.bin ourselves rather than rely on the /vendor symlinks.
#
# Reads the ext4 image with debugfs (no mounting, no root) and the NON-HLOS
# vfat image with mtools.
#
# Usage: harvest.sh [stock.zip | rootfs.ext4] [overlay-dir] [extra-dir]
#   arg1        a 1.2.x stock OS .zip (rootfs.ext4 + nonhlos.img are pulled
#               from it and board.bin is derived automatically), OR a bare
#               rootfs.ext4 (then set BOARD_BIN=<NON-HLOS wlan/bdwlang.elf>).
#               Default: the 1.2.30 headless zip in ~/.particle/downloads.
#   overlay-dir defaults to <repo>/rootfs_overlay
#   extra-dir   defaults to <repo>/firmware_extra
#
# Host deps: e2fsprogs (debugfs), zstd; plus unzip and mtools for a .zip.
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
DEFAULT_ZIP="$HOME/.particle/downloads/tachyon-ubuntu-24.04-RoW-headless-1.2.30.zip"
SRC=${1:-$DEFAULT_ZIP}
OVERLAY=${2:-$HERE/../../rootfs_overlay}
FW="$OVERLAY/lib/firmware"
EXTRA=${3:-$HERE/../../firmware_extra}
XFW="$EXTRA/lib/firmware"

command -v debugfs >/dev/null 2>&1 || { echo "debugfs (e2fsprogs) is required" >&2; exit 1; }

TMP=
cleanup() { [ -n "$TMP" ] && rm -rf "$TMP"; }
trap cleanup EXIT

if [ ! -e "$SRC" ]; then
    base=$(basename "$SRC" .zip)
    # Auto-download when the expected stock zip is missing and the Particle
    # CLI is on PATH (it lands in ~/.particle/downloads). region/variant/
    # version/distro are read from the expected filename
    # (tachyon-ubuntu-<distro>-<region>-<variant>-<version>.zip) unless
    # overridden via HARVEST_* env vars. Not possible inside the harvest
    # container (no particle there) — run it on the host, or fetch the zip
    # first.
    case "$base" in tachyon-ubuntu-*) parseable=1 ;; *) parseable= ;; esac
    if command -v particle >/dev/null 2>&1 && [ -n "$parseable" ]; then
        rest=${base#tachyon-ubuntu-}
        distro=${HARVEST_DISTRO:-$(echo "$rest" | cut -d- -f1)}
        region=${HARVEST_REGION:-$(echo "$rest" | cut -d- -f2)}
        variant=${HARVEST_VARIANT:-$(echo "$rest" | cut -d- -f3)}
        version=${HARVEST_VERSION:-$(echo "$rest" | cut -d- -f4)}
        echo "stock image missing — downloading via particle tachyon download-package"
        echo "  region=$region variant=$variant version=$version distro=$distro"
        particle tachyon download-package --region "$region" --variant "$variant" \
            --version "$version" --distro_version "$distro" \
            || { echo "download-package failed (try 'particle login' first)" >&2; exit 1; }
        [ -e "$SRC" ] || { echo "downloaded, but $SRC still not found — check ~/.particle/downloads" >&2; exit 1; }
    else
        cat >&2 <<EOF
stock image not found: $SRC

Download a Tachyon OS package first (the same one you flash with
'particle flash --tachyon'):

  particle tachyon download-package --region RoW --variant headless --version 1.2.30

It lands in ~/.particle/downloads; pass its .zip as the first argument, or
run this script on a host that has the particle CLI so it downloads for you.
The release is pinned by nerves_defconfig / the layout — keep it on the
1.2.x line.
EOF
        exit 1
    fi
fi

case "$SRC" in
*.zip)
    command -v unzip >/dev/null 2>&1 || { echo "unzip is required for a .zip source" >&2; exit 1; }
    command -v mcopy >/dev/null 2>&1 || { echo "mtools (mcopy) is required to read the NON-HLOS image" >&2; exit 1; }
    TMP=$(mktemp -d)
    echo "extracting rootfs.ext4 and nonhlos.img from $(basename "$SRC")..."
    unzip -oq "$SRC" rootfs.ext4 nonhlos.img -d "$TMP"
    IMG="$TMP/rootfs.ext4"
    # board.bin = the board's own Wi-Fi calibration from the NON-HLOS wlan/
    # dir (bdwlang.elf; bdwlan.elf is the older-format fallback).
    if mcopy -i "$TMP/nonhlos.img" ::/wlan/bdwlang.elf "$TMP/board.bin" 2>/dev/null \
       || mcopy -i "$TMP/nonhlos.img" ::/wlan/bdwlan.elf "$TMP/board.bin" 2>/dev/null; then
        BOARD_BIN="$TMP/board.bin"
    else
        echo "could not read wlan/bdwlan[g].elf from nonhlos.img" >&2; exit 1
    fi
    ;;
*)
    IMG="$SRC"
    : "${BOARD_BIN:?rootfs.ext4 given directly: set BOARD_BIN=<NON-HLOS wlan/bdwlang.elf>}"
    ;;
esac

rm -rf "$FW/ath11k" "$FW/qca" "$FW/qcom" "$FW/updates" "$FW/tachyon"
mkdir -p "$FW" "$OVERLAY/vendor"

# --- committed set -------------------------------------------------------
# ath11k: ship the REAL 2025 files from /lib/firmware/ath11k (NOT the
# updates/ symlinks into /vendor, whose amss is the broken 2024 build).
mkdir -p "$FW/ath11k"
debugfs -R "rdump /lib/firmware/ath11k/QCA6698AQ $FW/ath11k" "$IMG" >/dev/null

# --- gitignored set (re-harvested on demand) -----------------------------
debugfs -R "rdump /lib/firmware/updates $FW" "$IMG" >/dev/null
debugfs -R "rdump /lib/firmware/tachyon $FW" "$IMG" >/dev/null
# qcom/ also carries every other Qualcomm SoC (~230 MB); only qcm6490/ is ours
mkdir -p "$FW/qcom"
debugfs -R "rdump /lib/firmware/qcom/qcm6490 $FW/qcom" "$IMG" >/dev/null

# updates/ath11k only holds the /vendor wlan symlinks (incl. the broken amss)
# — drop it so nothing shadows the real 2025 files above.
rm -rf "$FW/updates/ath11k"
find "$FW" -type f -size 0 -delete

# board.bin: a real single-board calibration file (see header). Shipped for
# every ath11k hw dir we harvested.
for d in "$FW"/ath11k/*/hw*; do
    [ -d "$d" ] || continue
    cp "$BOARD_BIN" "$d/board.bin"
done
echo "board.bin from ${BOARD_BIN##*/} ($(wc -c <"$BOARD_BIN") bytes)"

# Any file still zstd-compressed: ship it plain (the kernel has
# FW_LOADER_COMPRESS_ZSTD but reported ENOENT for .zst files on hardware).
if command -v zstd >/dev/null 2>&1; then
    find "$FW" -type f -name '*.zst' -exec zstd -q -d --rm {} \;
fi
# Drop dangling symlinks that point WITHIN the tree (e.g. a Notice.txt.zst
# left over after the decompress). Keep the /vendor symlinks: they are
# meant to dangle on the build host and resolve at runtime once erlinit
# mounts core_nhlos_a on /vendor.
find "$FW" -type l | while IFS= read -r l; do
    case "$(readlink "$l")" in
        /vendor/*) : ;;
        *) [ -e "$l" ] || rm -f "$l" ;;
    esac
done

# --- split: everything that is not committed moves to the extra tree ------
rm -rf "$XFW"
mkdir -p "$XFW/updates"
mv "$FW/qcom" "$XFW/qcom"
for f in "$FW"/updates/*; do
    case "${f##*/}" in
        qca | qupv3fw.elf) : ;;
        *) mv "$f" "$XFW/updates/" ;;
    esac
done
for f in "$FW"/tachyon/*; do
    case "${f##*/}" in
        modem) : ;;
        *) mkdir -p "$XFW/tachyon" && mv "$f" "$XFW/tachyon/" ;;
    esac
done

echo "harvested:"
echo "  committed set in $FW: ath11k/ ($(du -sh "$FW/ath11k" | cut -f1)), updates/qca (BT), updates/qupv3fw.elf, tachyon/modem"
echo "  extra set in $XFW: qcom/ ($(du -sh "$XFW/qcom" 2>/dev/null | cut -f1)), updates/ ($(du -sh "$XFW/updates" 2>/dev/null | cut -f1))"
echo "  $(find "$FW" "$XFW" -type f | wc -l | tr -d ' ') files, $(find "$FW" "$XFW" -type l | wc -l | tr -d ' ') symlinks (into /vendor)"
echo "remember: /vendor is mounted from core_nhlos_a (erlinit.config) for BT + modem"
