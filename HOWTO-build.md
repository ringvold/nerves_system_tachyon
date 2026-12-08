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
 tag: "v0.1.0", runtime: false, targets: :tachyon}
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

## 2. First install (EDL, once per board)

The very first install cannot use the network, so it goes over USB in EDL
mode. The system ships a mix task that finds the `.fw` and the bootloader
for you and builds the bundle:

```sh
export MIX_TARGET=tachyon
mix tachyon.bundle                 # -> _build/.../images/<app>-bundle.zip
# put the board in EDL (hold power to red, keep holding to the yellow EDL LED)
mix tachyon.bundle --flash         # build and flash in one go
```

Options: `--stock <zip>` to pick a different stock OS package (defaults to the
1.2.24 headless zip in `~/.particle/downloads`) and `--out <dir>` for the
output location. Under the hood it runs `support/edl/build-bundle.sh`, which
you can also call directly with a `.fw` path if you prefer a plain script.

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
particle tachyon download-package --region RoW --variant headless --version 1.2.24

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

There is no public release index, but the CLI resolves "latest":

```sh
particle tachyon download-package --region RoW --variant headless
ls -t ~/.particle/downloads/tachyon-ubuntu-24.04-RoW-headless-*.zip | head -1
```

Compare that version to the one pinned in `nerves_defconfig`
(`tachyon-ubuntu-24.04-...-1.2.24`). When it is newer, re-harvest and re-test
before re-pinning. The kernel is pinned separately
(`stable-6.8.0-1058.59particle6`); a new OS usually bumps it.
