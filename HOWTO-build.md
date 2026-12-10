# Building and flashing Nerves firmware for the Tachyon

The short version: depend on a tagged release and Nerves downloads the
prebuilt system, complete with firmware, so you go straight to
`mix firmware`. Building the system yourself from a clone also works; the
Wi-Fi/BT firmware is committed, and the rest (needed for cellular data and
battery data) comes from one run of the firmware harvest.

## Prebuilt system or your own build

With a tag, Nerves fetches the prebuilt artifact from the release instead
of running Buildroot:

```elixir
{:nerves_system_tachyon,
 git: "https://git.pushin.eu/ringvold/nerves_system_tachyon.git",
 tag: "v0.2.0", runtime: false, targets: :tachyon}
```

To change the system, use a checkout and build it (about an hour the first
time, in Docker on macOS):

```elixir
{:nerves_system_tachyon, path: "../nerves_system_tachyon", runtime: false,
 targets: :tachyon, nerves: [compile: true]}
```

A build from a checkout only contains the firmware that is in git. Run
`sh support/firmware/harvest.sh` once to get the rest into `firmware_extra/`
(see the end of this file); without it there is no cellular data and no
battery data.

## 0. One-time host setup

- Elixir + Nerves (`mix archive.install hex nerves_bootstrap`).
- Docker (the Buildroot cross-build runs in a container on macOS).
- Particle CLI (`particle`) for downloading the stock OS package and for the
  first EDL install.

## 1. Build the application firmware

```sh
cd ../tachyon_hello                 # the example app; your app is the same
export MIX_TARGET=tachyon
mix deps.get
mix firmware                        # -> _build/tachyon_dev/nerves/images/tachyon_hello.fw
```

That is all a normal build needs — the committed overlay already carries the
ath11k Wi-Fi firmware, the Bluetooth symlinks and the GENI QUP firmware.

## Before you flash a board

Do these three things once per board, before the first install. They decide
whether the install lands where it should, and whether you can get back.

**EDL mode** is used for all of it: with USB-C and a battery connected, hold
the power button until the LED turns red and keep holding until it blinks
yellow. `particle tachyon identify` confirms the CLI sees the board. EDL
lives in the processor's ROM and is never touched by anything here, so it
is always the way back.

### 1. Back up the factory data

```sh
particle tachyon backup --output-dir ~/tachyon-backups/$(date +%F)
```

This saves the board's own data from UFS LUN 5: `nvdata1`, `nvdata2`,
`fsc`, `fsg`, `modemst1` and `modemst2`, which hold the IMEI, the RF
calibration and the modem's stored state. It is the one thing Particle's
downloadable OS packages cannot give back; a board without it does not get
on a cellular network again. Keep a copy somewhere other than this machine.

The Nerves system never writes LUN 5, and `rmtfs` runs read-only unless you
change that, so the backup is insurance against mistakes rather than against
normal operation.

### 2. Put the board on stock OS 1.2.30

```sh
MIX_TARGET=tachyon mix tachyon.stock                # or: --region NA
particle tachyon setup --variant headless --version ~/.particle/downloads/tachyon-ubuntu-24.04-RoW-headless-1.2.30.zip
```

`mix tachyon.stock`, run from your app, downloads the exact stock release
this system is pinned to (about 3 GB, with the Particle CLI) and prints
these steps with the right paths filled in. `--region` is `RoW` or `NA` to
match the board variant; it decides which modem firmware the package
carries. Without the mix task, the download is:

```sh
particle tachyon download-package --distro_version 24.04 --variant headless \
  --region RoW --version 1.2.30
```

Use exactly the release the install bundle is built with (1.2.30 unless you
pass `--stock`), not simply the newest. The install replaces only part of
the board and relies on the rest being what that release put there:

| Written by the install | Kept from the stock OS |
|---|---|
| `uefi_a`/`uefi_b` on LUN 6: Qualcomm's UEFI is replaced by our U-Boot | XBL, TrustZone, hypervisor and the rest of the boot chain |
| the LUN 0 partition table: Ubuntu's `system` becomes five Nerves partitions | `/vendor` (`core_nhlos_a`): modem firmware and Wi-Fi calibration |
| the Nerves partitions | SysCon firmware, and the factory data on LUN 5 |

[docs/storage-layout.md](docs/storage-layout.md) describes every LUN and
partition.

- **The bootloader is written at fixed sector numbers.** The bundle takes
  the position of `uefi_a`/`uefi_b` from the stock package and writes there
  without looking at the board's partition table. On a board with another
  LUN 6 layout it lands in the wrong place.
- **A board still on 20.04 or 1.1.x must be upgraded first.** That line has
  a different layout altogether (U-Boot inside XBL, no `uefi_a`), so the
  bundle would overwrite other partitions.
- **Releases newer than 1.2.30 are untested.** Compare them first (see
  "Checking for a new stock OS release").
- **SysCon firmware can only be updated from stock Ubuntu.** Once Ubuntu is
  gone there is no tool for it.

A wrong stock release does not brick the board, since EDL still works, but
it means a factory restore and starting over.

### 3. Boot Ubuntu once

Let the stock OS start and check that Wi-Fi and cellular work. That tells
you the hardware is fine before you change the OS, and gives the stock
tooling its chance to update the SysCon firmware.

`particle tachyon setup` asks you to log in and to pick a variant even with
a local package; with `--version` pointing at a file it flashes that file
("Using local version ..."). Ubuntu takes SSH keys only; `adb shell` over
USB gives a root shell.

Two things seen on stock 1.2.30:

- **Ubuntu can switch the active eSIM profile.** It enabled the profile the
  board shipped with ("3 AT", roaming, IPv4 only) and disabled the one
  that was active. Under Nerves, `TachyonCellular.ESIM.profiles/0` shows
  which is active and `enable/1` switches back.
- **The modem sometimes stays down under Ubuntu.** The stock kernel picks a
  random load address at each boot and can land on the memory the modem's
  file service needs (`failed to reserve memory for node 'memory@f8500000'`
  in the kernel log); `rmtfs` then fails and there is no modem until the
  next boot. Reboot Ubuntu if cellular is missing. Nerves is not affected:
  U-Boot loads the kernel at a fixed address.

### Getting back to stock

```sh
particle tachyon factory-restore                               # stock OS on all partitions
particle tachyon restore --input-dir ~/tachyon-backups/<date>  # only if the factory data is damaged
```

Both run with the board in EDL mode.

## 2. First install (EDL, once per board)

The very first install cannot use the network, so it goes over USB in EDL
mode. The system ships a mix task that finds the `.fw` and the bootloader
for you and builds the bundle:

```sh
export MIX_TARGET=tachyon
mix tachyon.bundle                 # -> _build/.../images/<app>-bundle.zip
# put the board in EDL (see "Before you flash a board")
mix tachyon.bundle --flash         # build and flash in one go
```

Options: `--stock <zip>` to pick a different stock OS package (defaults to the
1.2.30 headless zip in `~/.particle/downloads`) and `--out <dir>` for the
output location. Under the hood it runs `support/edl/build-bundle.sh`, which
you can also call directly with a `.fw` path if you prefer a plain script.

`--flash` first asks the board what is on it (`particle tachyon identify`).
It goes on when the board reports Ubuntu 24.04, stops when it reports
another OS, and stops when the OS cannot be told, which is also what a
board that already runs Nerves looks like; add `--force` to flash such a
board. Flashing by hand with `particle flash --tachyon <bundle>.zip` skips
the check.

This writes our U-Boot into `uefi_a`/`uefi_b`, the Nerves partition table, and
the firmware. Recovery is always `particle tachyon factory-restore` (or
`particle flash --tachyon <stock zip>`) plus `particle tachyon restore` for
the modem NV.

## 3. Updates after that (over Wi-Fi)

Once the device is on Wi-Fi (configure it with `VintageNetWiFi.quick_configure`
over the serial console, or bake credentials into the app config):

```sh
export MIX_TARGET=tachyon
mix firmware
mix upload 192.168.x.y            # writes the inactive A/B slot, reboots into it
```

No EDL, no USB. If the device was re-flashed via EDL without `KEEP_DATA=1` its
SSH host key changes; clear the stale entry with
`ssh-keygen -R 192.168.x.y` before the next upload.

## Harvesting the firmware blobs

Needed once when you build the system from a checkout (for the ADSP, CDSP,
IPA and GPU firmware in `firmware_extra/`), and again to move to a newer
stock OS. `harvest.sh` fetches the stock package itself when it is missing
and the `particle` CLI is on PATH (it downloads to `~/.particle/downloads`,
reading region/variant/version from the expected filename):

```sh
sh support/firmware/harvest.sh      # downloads via particle if needed, then harvests
```

The catch: harvest needs `debugfs`/`mtools`/`zstd`/`unzip`, which aren't on
macOS by default. So either install those (and `particle`) on the host, or
split it: fetch the zip on the host, then harvest in a throwaway container.

```sh
# 1. host: fetch the pinned package (omit --version for the newest)
particle tachyon download-package --region RoW --variant headless --version 1.2.30

# 2. container: harvest with no host tools needed (particle is not available
#    here, so the zip from step 1 must already exist)
docker run --rm --platform linux/arm64 \
  -e HOME=/root -v "$HOME/.particle/downloads":/root/.particle/downloads:ro \
  -v "$PWD":/repo alpine sh -c \
  'apk add -q e2fsprogs e2fsprogs-extra zstd unzip mtools && \
   sh /repo/support/firmware/harvest.sh'
```

`harvest.sh` pulls `rootfs.ext4` and `nonhlos.img` out of the zip, derives
`board.bin` from the NON-HLOS `wlan/` dir, and writes the committed
Wi-Fi/BT set to `rootfs_overlay/` and the heavy set to `firmware_extra/`. Re-pin the kernel/U-Boot/layout in
`nerves_defconfig` if the stock release moved them, then `mix firmware` again.

## Checking for a new stock OS release

Particle publishes every release in the `tachyon-composer` repository:

- https://github.com/particle-iot/tachyon-composer/releases, or
- `gh release list -R particle-iot/tachyon-composer --limit 10`

The Ubuntu 24.04 line is the plain `1.2.x` tags; tags such as `qli-2.0/...`
are other distributions. Each release lists its packages, and `versions.json`
at the tag pins what went into it (modem firmware `bp-fw`, kernel, RIL).
The CLI resolves "latest" too:

```sh
particle tachyon download-package --distro_version 24.04 --region RoW --variant headless
ls -t ~/.particle/downloads/tachyon-ubuntu-24.04-RoW-headless-*.zip | head -1
```

Compare with the release this system is pinned to (1.2.30). Two things
decide whether a newer one can be used:

1. **The partition layout**, because the install writes at fixed sectors.
   Compare the layout files of the two packages:

   ```sh
   for f in rawprogram0.xml rawprogram6.xml partition_ufs.xml; do
     cmp <(unzip -p old.zip "$f") <(unzip -p new.zip "$f") && echo "$f identical"
   done
   ```

   Checked 2026-12-08: all `rawprogram*.xml`, `patch*.xml` and
   `partition*.xml` files are identical in 1.2.24 and 1.2.30, and the GPT
   images differ only in their random GUIDs. `uefi_a`/`uefi_b` and the LUN 0
   partitions sit at the same sectors.
2. **The firmware set and the boot chain**, which a diff narrows down but
   does not settle. Between 1.2.24 and 1.2.30 the modem, Wi-Fi and
   Bluetooth firmware (`nonhlos.img`) is identical file for file, and of
   the firmware this system harvests only the ADSP and CDSP images differ.
   Moving up means re-harvesting from the new package, bumping the kernel
   tag, and testing on a board flashed with the new release before
   re-pinning. That was done for 1.2.30 on 2026-12-10: boot, reboot, Wi-Fi,
   cellular data over IPv4 and IPv6, and battery data all work.

The kernel is pinned separately (`stable-6.8.0-1058.59particle11` in
`nerves_defconfig`); a new OS release usually bumps it.
