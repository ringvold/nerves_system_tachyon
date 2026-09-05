#!/bin/sh
# Turn u-boot-dtb.bin into the "UEFI" image XBL loads from uefi_a/uefi_b on
# the 1.2.x (new-BP) Tachyon firmware: wrap it as a single-segment ELF at
# the stock uefi.elf load address (bin2elf.exs) and add a Qualcomm hash
# segment + test signature (qtestsign, image type "uefi"). Secure Boot is
# off on the Tachyon (SBL log: "Secure Boot: Off"), so the test signature
# is accepted. Verified on hardware 2026-09-05.
#
# Usage: make-uefi-elf.sh <u-boot-dtb.bin> <out u-boot-uefi.elf>
# Needs python3. The msm8916-mainline/qtestsign tools are cloned on demand
# into $QTESTSIGN_DIR (default ~/.cache/nerves-tachyon/qtestsign).
set -eu

UBOOT=${1:?u-boot-dtb.bin}
OUT=${2:?output u-boot-uefi.elf}
HERE=$(cd "$(dirname "$0")" && pwd)
QTESTSIGN_DIR=${QTESTSIGN_DIR:-$HOME/.cache/nerves-tachyon/qtestsign}
QTESTSIGN_URL=https://github.com/msm8916-mainline/qtestsign.git

if [ ! -f "$QTESTSIGN_DIR/qtestsign.py" ]; then
    mkdir -p "$(dirname "$QTESTSIGN_DIR")"
    git clone -q --depth 1 "$QTESTSIGN_URL" "$QTESTSIGN_DIR"
fi

TMP=$(mktemp)
trap 'rm -f "$TMP"' EXIT
elixir "$HERE/bin2elf.exs" "$UBOOT" "$TMP" >/dev/null
python3 "$QTESTSIGN_DIR/qtestsign.py" -v6 uefi -o "$OUT" "$TMP" >/dev/null
echo "wrote $OUT ($(wc -c < "$OUT" | tr -d ' ') bytes) from $(basename "$UBOOT")"
