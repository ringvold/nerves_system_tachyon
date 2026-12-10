#!/bin/sh
# One command to turn a built Nerves firmware into a flashable EDL bundle.
#
# Wraps the two steps you'd otherwise run by hand:
#   fw-to-images.sh   <fw> <u-boot-dtb.bin> <images-dir>
#   make-bundle.sh    <images-dir> <stock-zip> <out-dir>
# and finds u-boot-dtb.bin in the built system artifact for you.
#
# Usage: build-bundle.sh <firmware.fw> [stock-zip] [out-dir]
#   firmware.fw   from `mix firmware`
#                 (…/_build/<target>_dev/nerves/images/<app>.fw)
#   stock-zip     a 1.2.x Tachyon OS .zip; default: the 1.2.30 headless
#                 package in ~/.particle/downloads
#   out-dir       bundle output; default: <fw dir>/<fw name>-bundle
#
# Result: <out-dir>.zip — flash it with the board in EDL:
#   particle flash --tachyon <out-dir>.zip
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
FW=${1:?firmware.fw (from mix firmware)}
STOCK=${2:-$HOME/.particle/downloads/tachyon-ubuntu-24.04-RoW-headless-1.2.30.zip}
OUT=${3:-${FW%.fw}-bundle}

[ -f "$FW" ] || { echo "no such firmware: $FW" >&2; exit 1; }
[ -f "$STOCK" ] || { echo "no such stock zip: $STOCK (particle tachyon download-package ...)" >&2; exit 1; }

# u-boot-dtb.bin comes from the built nerves_system_tachyon artifact.
UBOOT=$(ls -t "$HOME"/.nerves/artifacts/nerves_system_tachyon-portable-*/images/u-boot-dtb.bin 2>/dev/null | head -1 || true)
[ -n "${UBOOT:-}" ] && [ -f "$UBOOT" ] || {
    echo "u-boot-dtb.bin not found under ~/.nerves/artifacts — build the system first (mix firmware)" >&2
    exit 1
}

IMAGES=$(mktemp -d)
trap 'rm -rf "$IMAGES"' EXIT

echo "==> extracting images from $(basename "$FW")"
sh "$HERE/fw-to-images.sh" "$FW" "$UBOOT" "$IMAGES" >/dev/null

echo "==> assembling bundle against $(basename "$STOCK")"
rm -rf "$OUT" "$OUT.zip"
sh "$HERE/make-bundle.sh" "$IMAGES" "$STOCK" "$OUT" >/dev/null

echo "bundle ready: $OUT.zip"
echo "flash it (board in EDL):  particle flash --tachyon $OUT.zip"
