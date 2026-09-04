#!/bin/sh
# Embed our U-Boot into a stock Tachyon XBL on the host and test-sign it —
# the same patchxbl.py + qtestsign.py steps Particle's tachyon-u-boot
# install.sh runs on the device, minus the device. The result is written raw
# to xbl_a (LUN 1) and xbl_b (LUN 2), sector 6, by the EDL bundle. Secure
# Boot is off on the Tachyon (SBL log: "Secure Boot: Off"), so the
# qtestsign test signature is accepted.
#
# Usage: patch-xbl.sh <stock xbl.elf> <u-boot-dtb.bin> <out xbl-nerves.elf>
# Needs python3. The msm8916-mainline/qtestsign tools are cloned on demand
# into $QTESTSIGN_DIR (default ~/.cache/nerves-tachyon/qtestsign).
set -eu

XBL=${1:?stock xbl.elf}
UBOOT=${2:?u-boot-dtb.bin}
OUT=${3:?output xbl-nerves.elf}
QTESTSIGN_DIR=${QTESTSIGN_DIR:-$HOME/.cache/nerves-tachyon/qtestsign}
QTESTSIGN_URL=https://github.com/msm8916-mainline/qtestsign.git

if [ ! -f "$QTESTSIGN_DIR/patchxbl.py" ]; then
    mkdir -p "$(dirname "$QTESTSIGN_DIR")"
    git clone -q --depth 1 "$QTESTSIGN_URL" "$QTESTSIGN_DIR"
fi

TMP=$(mktemp)
trap 'rm -f "$TMP"' EXIT
python3 "$QTESTSIGN_DIR/patchxbl.py" -o "$TMP" -c "$UBOOT" "$XBL" >/dev/null
python3 "$QTESTSIGN_DIR/qtestsign.py" -v6 abl -o "$OUT" "$TMP" >/dev/null
echo "wrote $OUT ($(wc -c < "$OUT" | tr -d ' ') bytes) from $(basename "$XBL") + $(basename "$UBOOT")"
