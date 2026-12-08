# Firmware provenance and licensing

The blobs under `rootfs_overlay/lib/firmware/` are **not** original work of
this project. `harvest.sh` extracts them from a stock Particle Tachyon OS
image, which combines two upstream sources:

- **Ubuntu `linux-firmware`** — the ath11k Wi-Fi (`QCA6698AQ`) and `qca`
  Bluetooth firmware originate here. These are Qualcomm/Atheros binaries
  redistributed by Ubuntu under Qualcomm's binary-redistribution terms
  (see kernel.org `linux-firmware` `WHENCE` and the `LICENSE.QualcommAtheros*`
  files). Binary redistribution is generally permitted with the license kept
  intact; modification and reverse engineering are not.
- **Particle `tachyon-firmware`** — the Tachyon-specific pieces (the
  NON-HLOS calibration, the QUP firmware, and the remoteproc/GPU/modem
  images). In the 1.2.24 image this package ships a Debian copyright file
  that is an **unfilled template** (`Source: <url://example.com>`,
  `NO_LICENSE_TEXT_FOUND`), i.e. Particle does not state clear terms.

Because the terms are at best "binary redistribution, license intact" and at
worst unspecified, treat everything here as **personal use only**:

- Fine: building and running your own firmware on your own Tachyon.
- Not fine without checking: redistributing the built image, or committing
  these blobs to a public repository.

Where the blobs end up:

- **In git:** only the small Wi-Fi/BT/QUP set (`rootfs_overlay/lib/firmware`).
- **Not in git:** the heavy ADSP/CDSP/IPA/GPU/video set. `harvest.sh` writes
  it to `firmware_extra/`, and a build copies it into the image when that
  directory exists.
- **In the prebuilt system artifacts** attached to this repository's
  releases: both sets. Those artifacts are built with `firmware_extra/`
  present, so they redistribute the Particle `tachyon-firmware` blobs whose
  terms are not stated. That was a deliberate choice by the maintainer; if
  you are a rights holder and object, open an issue and the artifacts will
  be replaced by ones without them.

A build from a clean checkout without `firmware_extra/` boots with Wi-Fi and
Bluetooth and the modem registers, but has no cellular data (IPA firmware)
and no battery data (ADSP firmware). If
you need certainty on the terms for a specific file, cross-reference it
against kernel.org `linux-firmware`'s `WHENCE`, or ask Particle for the
`tachyon-firmware` license.
