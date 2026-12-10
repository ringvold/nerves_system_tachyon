# Nerves System for the Particle Tachyon

This is the base Nerves System configuration for the
[Particle Tachyon](https://www.particle.io/tachyon/) single-board computer
(Qualcomm Dragonwing QCM6490).

**Status: boots on hardware.** Nerves boots to an IEx prompt on the serial
console, Wi-Fi works, and A/B firmware updates over `mix upload` are
verified. See [HOWTO-build.md](HOWTO-build.md) for the build/flash/upload
flow and [project-brief.md](project-brief.md) for the plan.

| Feature        | Description                                            |
| -------------- | ------------------------------------------------------ |
| CPU            | Qualcomm QCM6490 (8× Kryo 670, aarch64)                |
| Memory         | 4–8 GB DRAM                                            |
| Storage        | 64–128 GB UFS                                          |
| Linux kernel   | Particle's Qualcomm-based kernel fork (6.8)            |
| IEx terminal   | Serial console via the 10-pin debug connector          |
| GPIO, I2C, SPI | Yes - [Elixir Circuits](https://github.com/elixir-circuits) (40-pin header) |
| WiFi           | Working — ath11k, WCN6855 / QCA6698AQ on PCIe          |
| Bluetooth      | Firmware present (WCN6855); not yet exercised          |
| 5G modem       | Works: data over LTE/5G NR, QMI over QRTR from Elixir    |
| Ethernet       | No built-in Ethernet (USB adapters possible)           |
| HW watchdog    | Qualcomm driver built in; heartbeat not yet wired      |

## Architecture

The Tachyon boots through Qualcomm's proprietary boot chain into open-source
U-Boot, which then boots Linux. On the 1.2.x line XBL loads a "UEFI" image
from `uefi_a`/`uefi_b`; we put our U-Boot there in place of Qualcomm's UEFI,
so XBL hands off straight to U-Boot:

```
BootROM → XBL (Qualcomm, untouched) → U-Boot (our build, in uefi_a/b) → Linux
```

Because real U-Boot runs on this board, the Nerves A/B firmware update model
follows the `nerves_system_bbb` pattern rather than the Raspberry Pi one:

* fwup writes A/B root filesystem partitions on UFS
* The U-Boot environment selects the active slot; `nerves_runtime` /
  `uboot_env` toggle it from Elixir
* U-Boot's boot logic (`uboot/uboot.env`) reverts to the previous slot if new
  firmware never validates itself

Qualcomm-owned partitions (XBL, ABL, modem, fsg, …) are never written by this
system. Only the U-Boot environment, boot, and Nerves-created rootfs/app
partitions are touched.

## Safety / recovery

Before flashing anything to a Tachyon:

1. Back up manufacturing/provisioning data per Particle's "Restoring Back to
   Factory Firmware" docs. A restored device won't function without it.
2. Verify EDL mode works (unplug power, reconnect USB-C + battery, hold the
   power button ~3 s until the LED flashes yellow). The Particle CLI can
   reflash factory firmware from `linux-dist.particle.io` — this is the
   recovery path for every flash operation.

Known SysCon quirk: with no battery attached ("fake battery mode"), `reboot`
powers the board off instead of rebooting. Keep a battery attached during
development or expect to press the power button after reboots.

## Storage layout (UFS LUN 0)

The Tachyon's UFS uses **4096-byte logical sectors**. The system targets the
tachyon-composer 24.04 layout shipped by the `tachyon-ubuntu-24.04-*-1.2.x`
packages ("new-BP" line; boot chain XBL → UEFI → GRUB). Stock LUN 0
(`/dev/sda`) has `efi` (512 MiB ESP), `persist`, `misc` and `system`
(~116 GiB Ubuntu rootfs). Nerves keeps p1-p3 untouched and replaces
`system` with five partitions (all 1 MiB-aligned):

| # | Name      | Start (4K LBA) | End (4K LBA) | Size     | Contents                              |
|---|-----------|----------------|--------------|----------|---------------------------------------|
| 4 | uboot_env | 139264         | 139519       | 1 MiB    | Raw U-Boot env (128 KiB) at start     |
| 5 | boot      | 139520         | 172287       | 128 MiB  | Raw kernel+DTB slots A/B (no FS)      |
| 6 | rootfs_a  | 172288         | 303359       | 512 MiB  | squashfs                              |
| 7 | rootfs_b  | 303360         | 434431       | 512 MiB  | squashfs                              |
| 8 | data      | 434432         | last usable  | ~115 GiB | f2fs application data                 |

The `boot` partition carries no filesystem: fwup can only create 512-byte
sector FAT and U-Boot refuses FAT whose sector size differs from the
device's 4096, so kernel and DTB are written raw at fixed offsets
(`fwup_include/fwup-common.conf`) and read back with `scsi read`.

U-Boot itself does not live on LUN 0. XBL loads the "UEFI" image from
`uefi_a`/`uefi_b` on LUN 6; our U-Boot (env-SCSI patches, `uboot/`) is
wrapped as a test-signed ELF (`support/edl/bin2elf.exs` + `qtestsign`, Secure
Boot is off on the Tachyon) and written there in place of the stock
Qualcomm UEFI. XBL, the rest of LUN 6, and the modem NV on LUN 5 are never
touched. A bad bootloader is always recoverable via EDL factory restore.

fwup never writes a partition table on this platform. The whole initial
install — GPT, U-Boot and firmware — is one EDL flash of the bundle built by
`support/edl/make-bundle.sh` (see `support/edl/README.md`); `mix upload`
handles everything after that. For reference, the equivalent sgdisk
commands on a stock board are:

```sh
sgdisk --delete=4 /dev/sda
sgdisk --new=4:139264:139519  --typecode=4:8DA63339-0007-60C0-C436-083AC8230908 --change-name=4:uboot_env /dev/sda
sgdisk --new=5:139520:172287  --typecode=5:EBD0A0A2-B9E5-4433-87C0-68B6B72699C7 --change-name=5:boot /dev/sda
sgdisk --new=6:172288:303359  --typecode=6:0FC63DAF-8483-4772-8E79-3D69D8477DE4 --change-name=6:rootfs_a /dev/sda
sgdisk --new=7:303360:434431  --typecode=7:0FC63DAF-8483-4772-8E79-3D69D8477DE4 --change-name=7:rootfs_b /dev/sda
sgdisk --new=8:434432:30599162 --typecode=8:0FC63DAF-8483-4772-8E79-3D69D8477DE4 --change-name=8:data /dev/sda
```

The legacy 1.1.x line (20.04-base packages, U-Boot patched into XBL, gen-1
GPT) is preserved on the `legacy-1.1.x` branch.

## Using the system

To build firmware for the Tachyon:

```sh
export MIX_TARGET=tachyon
mix deps.get
mix firmware
```

The first install goes over USB in EDL mode: `mix tachyon.bundle` turns the
`.fw` into one flashable bundle (add `--flash` to flash it), then every
update after that is `mix upload` over Wi-Fi. The full flow — including Wi-Fi
setup and refreshing the firmware blobs — is in
[HOWTO-build.md](HOWTO-build.md).

This system is not published to hex.pm; reference it from your project as a
git/path dependency:

```elixir
{:nerves_system_tachyon,
 git: "https://git.pushin.eu/ringvold/nerves_system_tachyon.git",
 tag: "v0.3.0", runtime: false, targets: :tachyon}
```

### Which stock OS release a system version goes with

The board has to be on a stock Tachyon OS release the system is known to
work with before the first install, because the Qualcomm boot chain and the
modem firmware on the board come from the stock release, not from this
system (see [HOWTO-build.md](HOWTO-build.md), "Before you flash a board").
`mix tachyon.stock` downloads the release a system version is pinned to.

| System            | Kernel     | Firmware harvested from | Verified on stock | Not tested on |
|-------------------|------------|-------------------------|-------------------|---------------|
| v0.1.0, v0.1.1    | particle6  | 1.2.24                  | 1.2.24            | 1.2.30        |
| v0.2.0            | particle11 | 1.2.30                  | 1.2.30            | 1.2.24 (see below) |
| v0.3.0            | particle11 | 1.2.30                  | 1.2.30            | 1.2.24             |

"Verified" means installed and run on hardware: boot, Wi-Fi, cellular data.
The kernel column is the `stable-6.8.0-1058.59particleN` tag of Particle's
kernel; stock 1.2.24 ships particle7 and 1.2.30 ships particle11.

v0.2.0 was also run, before its release, on a board on stock 1.2.24 with the firmware harvested
from 1.2.24 (the particle11 kernel on the older boot chain), and that
worked. What is not tested is v0.2.0 as released, with the firmware
from 1.2.30, on a 1.2.24 board. The two firmware sets differ only in the
ADSP and CDSP images.

v0.3.0 has the same kernel and firmware as v0.2.0 on a newer Buildroot
(nerves_system_br 1.36.1), and updates a v0.2.0 board with `mix upload`.

With a tag, Nerves downloads the prebuilt system from the release, firmware
included. When building from a checkout, the Wi-Fi/Bluetooth firmware is
committed under `rootfs_overlay/lib/firmware`, and the rest (needed for
cellular data and battery data) is harvested from a stock OS package into
`firmware_extra/` with `support/firmware/harvest.sh`. The blobs are
Qualcomm/Particle-owned; see `support/firmware/NOTICE.md`.

## Console access

The IEx console is on the Linux serial console UART, exposed on the 10-pin
(2×5) debug connector. Particle's debug adapter breaks this out together with
the SysCon UART. Serial settings: 115200 8N1.

## Provenance

This repository started as a clone of
[`nerves_system_rpi5`](https://github.com/nerves-project/nerves_system_rpi5)
(toolchain and Buildroot skeleton) with boot logic modeled on
[`nerves_system_bbb`](https://github.com/nerves-project/nerves_system_bbb)
(real U-Boot A/B slot selection).
