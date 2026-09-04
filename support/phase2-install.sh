#!/bin/sh
# One-shot Phase 2 installer for the Particle Tachyon Nerves port.
#
# Run ONLY from the RAM-booted rescue shell (our Buildroot rootfs loaded as
# initramfs from the U-Boot prompt) — never from a system running off
# /dev/sda4. It carves the stock `system` partition (1.2.x layout) into the
# Nerves layout (p4-p8, see README.md) and applies the complete firmware
# with fwup. The EDL bundle (support/edl/make-bundle.sh) does the same
# without needing a shell on the device and is the preferred path; this
# script is the fallback. Stock Ubuntu becomes unbootable afterwards; the
# recovery path is EDL restore of the factory firmware.
set -e

echo "=== GPT before ==="
sgdisk --print /dev/sda

sgdisk --delete=4 /dev/sda
sgdisk --new=4:139264:139519   --typecode=4:8DA63339-0007-60C0-C436-083AC8230908 --change-name=4:uboot_env /dev/sda
sgdisk --new=5:139520:172287   --typecode=5:EBD0A0A2-B9E5-4433-87C0-68B6B72699C7 --change-name=5:boot /dev/sda
sgdisk --new=6:172288:303359   --typecode=6:0FC63DAF-8483-4772-8E79-3D69D8477DE4 --change-name=6:rootfs_a /dev/sda
sgdisk --new=7:303360:434431   --typecode=7:0FC63DAF-8483-4772-8E79-3D69D8477DE4 --change-name=7:rootfs_b /dev/sda
sgdisk --new=8:434432:30599162 --typecode=8:0FC63DAF-8483-4772-8E79-3D69D8477DE4 --change-name=8:data /dev/sda

echo "=== GPT after ==="
sgdisk --print /dev/sda

echo "=== fwup complete ==="
fwup -a -d /dev/sda -t complete -i /opt/tachyon.fw

# busybox in the rescue rootfs has no sync applet; flush via sysrq instead.
# fwup already fsync's the device, so this is belt-and-suspenders.
echo s > /proc/sysrq-trigger 2>/dev/null || true
echo "=== INSTALL-OK ==="
