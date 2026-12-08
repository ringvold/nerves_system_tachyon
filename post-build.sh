#!/usr/bin/env bash

set -e

# Create the fwup ops script to handling MicroSD/eMMC operations at runtime
# NOTE: revert.fw is the previous, more limited version of this. ops.fw is
#       backwards compatible.
mkdir -p $TARGET_DIR/usr/share/fwup
$HOST_DIR/usr/bin/fwup -c -f $NERVES_DEFCONFIG_DIR/fwup-ops.conf -o $TARGET_DIR/usr/share/fwup/ops.fw
ln -sf ops.fw $TARGET_DIR/usr/share/fwup/revert.fw

# Copy the fwup includes to the images dir
cp -rf $NERVES_DEFCONFIG_DIR/fwup_include $BINARIES_DIR

# Firmware that is not in git (ADSP, CDSP, IPA, GPU, ...): harvested from a
# stock image into firmware_extra/ by support/firmware/harvest.sh. Without it
# the system still boots with Wi-Fi and Bluetooth, and the modem registers,
# but there is no cellular data (IPA) or battery data (ADSP).
if [ -d "$NERVES_DEFCONFIG_DIR/firmware_extra" ]; then
    cp -a "$NERVES_DEFCONFIG_DIR/firmware_extra/." "$TARGET_DIR/"
else
    echo "post-build: no firmware_extra/ - building without the harvested remoteproc firmware"
fi
