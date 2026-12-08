# Changelog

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
