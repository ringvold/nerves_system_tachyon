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

Only the small Wi-Fi/BT/QUP set is committed (what the system uses); the
heavy GPU/DSP/modem blobs stay gitignored and are re-harvested on demand. If
you need certainty on the terms for a specific file, cross-reference it
against kernel.org `linux-firmware`'s `WHENCE`, or ask Particle for the
`tachyon-firmware` license.
