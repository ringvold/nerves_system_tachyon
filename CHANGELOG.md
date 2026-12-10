# Changelog

## v0.3.0

Goes with stock OS 1.2.30, like v0.2.0, and updates a v0.2.0 board over
the network (`mix upload`); nothing in the boot chain or the partition
layout changes.

* nerves_system_br 1.36.1 (was 1.34.1): Buildroot 2026.11 (was 2026.05),
  Erlang/OTP 29.2, fwup 1.17.2, and half a year of security fixes.
  Verified on a board on stock 1.2.30: boot, firmware validation, Wi-Fi,
  cellular data over IPv4 and IPv6, eSIM profiles, SMS service, battery
  data and the Bluetooth adapter. GNSS was not tested (board indoors).
* Buildroot now has its own `qrtr`, `rmtfs` and `tqftpserv` packages. This
  system uses Buildroot's `qrtr` and `tqftpserv` and drops its own.
  Buildroot's `rmtfs` needs udev, which Nerves does not have, so the
  udev-free build stays, renamed to `tachyon-rmtfs`
  (`BR2_PACKAGE_TACHYON_RMTFS`); it installs the same `/usr/bin/rmtfs`.
* `nerves_defconfig` names the toolchain's GCC version
  (`BR2_TOOLCHAIN_EXTERNAL_GCC_15`); Buildroot 2026.11 otherwise assumes
  GCC 16 and stops.
* The kernel is built without debug info (DWARF5 and BTF, inherited from
  Ubuntu's config). The kernel build directory goes from 23 GB to 4.8 GB
  and a whole build from 32 GB to 15 GB. The kernel image and the firmware
  are the same size as before, and nothing on the board changes.
* `mix tachyon.bundle --flash` asks the board what is on it before
  flashing (`particle tachyon identify`): it goes on for a board on the
  Ubuntu 24.04 layout, refuses another OS, and wants `--force` when the OS
  cannot be told, as on a board that already runs Nerves.

## v0.2.0

This version goes with stock OS 1.2.30; v0.1.1 goes with 1.2.24. The
verified way to move a board from v0.1.1 is to flash stock 1.2.30 and
install again (HOWTO-build.md, "Before you flash a board"). Updating a
board that is still on the 1.2.24 boot chain over Wi-Fi is not tested with
this release's firmware set; the same kernel with the 1.2.24 firmware set
did run there.

* Kernel `stable-6.8.0-1058.59particle11` (was particle6), the kernel of
  stock OS 1.2.30: camera regulators and a CAMSS fix in the devicetree,
  battery charge current levels, DisplayPort/USB-C fixes and a crypto CVE
  backport.
* Pinned to stock OS 1.2.30 (was 1.2.24): `mix tachyon.stock`, the bundle
  and the harvest script default to it, and the firmware is harvested from
  it (only the ADSP and CDSP images differ from 1.2.24). Verified on a
  board flashed with stock 1.2.30: boot, reboot, Wi-Fi, cellular data over
  IPv4 and IPv6, battery data.
* `mix tachyon.stock` prints the setup command with `--variant headless`.
* README: which stock OS release each system version goes with.

## v0.1.1

* `mix tachyon.stock` downloads the exact stock Tachyon OS release the system
  is built against (1.2.24) and prints the steps to take before the first
  install. `mix tachyon.bundle` takes its default package from the same
  place, and no longer suggests a download command that fetched the newest
  release.
* `HOWTO-build.md`: "Before you flash a board" (back up the factory data,
  which stock release the board has to be on and why) and how to check for
  and compare newer stock releases. The partition layout is the same in
  1.2.24 and 1.2.30.

No change to what is built: the kernel, U-Boot, packages and firmware are
those of v0.1.0.

## v0.1.0

Initial development version. Forked from `nerves_system_rpi5` v2.1.1 and
re-targeted at the Particle Tachyon (Qualcomm QCM6490):

* aarch64 glibc toolchain and Buildroot skeleton retained from rpi5
* Boot/A-B update logic rebuilt on the real-U-Boot pattern from
  `nerves_system_bbb` (boot script + U-Boot environment slot selection with
  revert-on-failed-boot)
* Raspberry Pi boot firmware, config.txt/cmdline.txt, and Broadcom-specific
  packages removed
