# Storage layout

The Tachyon boots from UFS flash, not from an SD card or eMMC. UFS is split
into seven **logical units (LUNs)**. Each LUN is a disk of its own with its
own GPT partition table, and Linux shows them as `/dev/sda` (LUN 0) to
`/dev/sdg` (LUN 6). The sector size is 4096 bytes, so every sector number
below is a 4K sector.

How the flash is divided into LUNs is fixed when the chip is provisioned.
Flashing only changes the partitions inside a LUN.

The numbers here are read from the layout files of the stock OS package
(`rawprogram0.xml` to `rawprogram6.xml`), release 1.2.24. Release 1.2.30 has
the same layout.

## The seven LUNs

| LUN | Linux | Partitions                                                 | What it is                                               | Written by Nerves?         |
| --- | ----- | ---------------------------------------------------------- | -------------------------------------------------------- | -------------------------- |
| 0   | `sda` | `efi`, `persist`, `misc`, `system`                         | the operating system                                     | yes                        |
| 1   | `sdb` | `xbl_a`, `xbl_config_a`, `xbl_b`, `xbl_config_b`           | XBL, Qualcomm's first boot loader                        | no                         |
| 2   | `sdc` | the same four as LUN 1                                     | second copy of XBL                                       | no                         |
| 3   | `sdd` | `cdt`, `usb_fw`, `ddr_a`, `ddr_b`                          | board description (CDT), USB firmware, DDR training data | no                         |
| 4   | `sde` | `abl_a`, `abl_b`, `uefivarstore`                           | ABL boot loader and UEFI variables                       | no                         |
| 5   | `sdf` | `fsc`, `fsg`, `modemst1`, `modemst2`, `nvdata1`, `nvdata2` | the board's factory data                                 | no, never                  |
| 6   | `sdg` | 53 partitions, most in an A and a B copy                   | the firmware set                                         | only `uefi_a` and `uefi_b` |

## LUN 0: where Nerves lives

Stock layout:

| #   | Name      | Start sector | Size              | Content                                         |
| --- | --------- | ------------ | ----------------- | ----------------------------------------------- |
| 1   | `efi`     | 6            | 512 MiB           | EFI system partition with GRUB                  |
| 2   | `persist` | 131078       | 30 MiB            | ext4, settings that survive OS updates          |
| 3   | `misc`    | 138758       | 1 MiB             | setup configuration written by the Particle CLI |
| 4   | `system`  | 139014       | rest of the flash | Ubuntu's root filesystem                        |

Nerves keeps the first three and replaces `system` with five partitions:

| #   | Name                     | Start sector | Size              | Content                                                              |
| --- | ------------------------ | ------------ | ----------------- | -------------------------------------------------------------------- |
| 1-3 | `efi`, `persist`, `misc` | as stock     | as stock          | untouched and unused                                                 |
| 4   | `uboot_env`              | 139264       | 1 MiB             | U-Boot environment: active slot, validation state, firmware metadata |
| 5   | `boot`                   | 139520       | 128 MiB           | kernel and devicetree for slots A and B, as raw sectors              |
| 6   | `rootfs_a`               | 172288       | 512 MiB           | root filesystem A (squashfs)                                         |
| 7   | `rootfs_b`               | 303360       | 512 MiB           | root filesystem B (squashfs)                                         |
| 8   | `data`                   | 434432       | rest of the flash | application data, mounted on `/root` (f2fs)                          |

Partition 5 has no filesystem. fwup can only write FAT with 512-byte
sectors, which U-Boot refuses on a 4K device, so the kernel and devicetree
are written to fixed places and U-Boot reads them with `scsi read`:

| Image      | Slot A         | Slot B         | Area   |
| ---------- | -------------- | -------------- | ------ |
| Kernel     | sector 0x22100 | sector 0x26100 | 60 MiB |
| Devicetree | sector 0x25D00 | sector 0x29D00 | 4 MiB  |

A firmware update over the network (`mix upload`) writes the inactive
slot's kernel, devicetree and root filesystem, then flips the slot in the
U-Boot environment. Only the first install over EDL also writes the
partition table.

`fwup_include/fwup-common.conf` gives the same offsets in 512-byte units,
which is what fwup counts in.

## LUN 5: the factory data

The IMEI, the RF calibration, the Wi-Fi and Bluetooth MAC addresses and the
modem's stored state. It is unique to each board and cannot be downloaded
from Particle. Nothing in the install or update path writes here.

`particle tachyon backup` saves exactly this and nothing else. With the
board in EDL mode it reads the partition tables of all seven LUNs to find
them, then reads six partitions raw: `nvdata1`, `nvdata2`, `fsc`, `fsg`,
`modemst1` and `modemst2`. They end up as `<device id>_<name>.backup` files
in `manufacturing_backup_<device id>.zip` (newer CLI versions add a
`backup.json` describing them), by default under `~/.particle/backups`. It
takes about fifteen seconds. `particle tachyon restore` writes the same six
back. (Checked against the CLI's `backup-restore-tachyon.js` and the log of
a backup.)

The archive is about 6 MB. Keep more than one copy, and not only on the
machine you develop on.

`rmtfs` serves `modemst1`, `modemst2`, `fsg` and `fsc` to the modem. This
system starts it read-only by default, so the modem's own writes stay in
memory.

## LUN 6: the firmware set

Everything the processor needs before and beside Linux, most of it in an A
and a B copy. The ones that matter here:

| Partition                                     | Start sector   | Size              | Content                                                                                    |
| --------------------------------------------- | -------------- | ----------------- | ------------------------------------------------------------------------------------------ |
| `uefi_a` / `uefi_b`                           | 17094 / 92706  | 5 MiB each        | Qualcomm's UEFI on stock. The Nerves install puts U-Boot here                              |
| `core_nhlos_a` / `core_nhlos_b`               | 31770 / 107646 | 170 MiB each      | FAT, mounted read-only on `/vendor`: modem firmware, Bluetooth firmware, Wi-Fi calibration |
| `tz`, `hyp`, `aop`, `devcfg`, `shrm`, `cpucp` | various        | 0.1 to 8 MiB each | TrustZone, the hypervisor and other pieces of the boot chain                               |
| `dtb_a` / `dtb_b`                             | 134 / 75810    | 64 MiB each       | the devicetree the stock boot chain uses                                                   |
| `qupfw_a` / `qupfw_b`                         | 30694 / 106306 | 80 KiB each       | firmware for the serial engines (UART, I2C, SPI)                                           |

The install writes `uefi_a` and `uefi_b` at those sector numbers without
looking at the board's partition table. Everything else on LUN 6 is what
the stock OS release put there, and Nerves runs on top of it. Both are the
reason a board has to be on the right stock release before Nerves is
installed; see "Before you flash a board" in
[HOWTO-build.md](../HOWTO-build.md).

## How a boot uses them

```
ROM -> XBL (LUN 1/2) -> firmware set on LUN 6 (TrustZone, hypervisor, ...)
    -> U-Boot (uefi_a/b on LUN 6)
    -> reads its environment (LUN 0 p4), picks slot A or B
    -> loads kernel and devicetree (LUN 0 p5)
    -> Linux mounts the root filesystem (LUN 0 p6 or p7),
       /root (LUN 0 p8) and /vendor (LUN 6 core_nhlos_a)
```

## Partitions versus LUNs

The partitions inside a LUN are ours to arrange. Nearly all the space is in
LUN 0, and its partition table can be rewritten freely: that is what the
install does when it replaces `system` with five partitions, and
`particle tachyon factory-restore` undoes it. A different split, such as a
larger root filesystem or an extra partition, is a change to the LUN 0
partition table and nothing more.

How many LUNs there are and how big each is belongs to the factory. It is
technically possible to change: the division is stored in the UFS chip's
configuration descriptor, the EDL programmer can write it, and the stock
package carries a provisioning file (`provision_ufs22.xml`). Do not:

- It erases the whole chip, including the factory data on LUN 5.
- The boot chain expects this division. The processor's ROM and XBL look
  for the boot loader on particular LUNs.
- Some fields of the descriptor can be written only once, and a wrong or
  interrupted provisioning can leave the chip unusable. EDL does not help
  then, because it needs a working chip to write to.
- Particle's tools and every stock package assume LUN 0 to 6 as they are.

Whether the descriptor is locked on the Tachyon has not been checked.

## What can be put back

| What                                  | How to put it back                                                                            |
| ------------------------------------- | --------------------------------------------------------------------------------------------- |
| LUN 0 to 4 and LUN 6, with exceptions | `particle tachyon factory-restore` rewrites the partitions the stock package has an image for |
| LUN 5                                 | only from your own backup (`particle tachyon restore`)                                        |
| the division into LUNs                | set at provisioning; see above                                                                |

EDL mode, which all of these go through, is in the processor's ROM and is
not stored on the flash at all.

### What a factory restore does not rewrite

The stock package has no image for these partitions, so a restore creates
them in the partition table and leaves their content alone:

| LUN | Partitions                                                                                                  | Assessment                                                                                           |
| --- | ----------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| 0   | `persist`, `misc`                                                                                           | `misc` is written by the Particle CLI at setup. `persist` only holds rmtfs links; stock recreates it |
| 3   | `ddr_a`, `ddr_b`, `usb_fw`                                                                                  | DDR training data is regenerated by the boot loader                                                  |
| 4   | `abl_a`, `abl_b`, `uefivarstore`                                                                            | UEFI variables are created again                                                                     |
| 5   | all of them                                                                                                 | irreplaceable; this is what `particle tachyon backup` saves                                          |
| 6   | `devinfo`, `secdata`, `qweslicstore`, `dip`, `limits`, `apdp`, `mdtp`, `qmcs`, `splash`, `logfs`, `logdump` | logs, caches and unused features; the ones that could matter were read and found empty, see below    |

Particle's own backup tool saves LUN 5 only, and its source says why
`persist` is left out: the MAC addresses are in the modem data, and
`persist` holds only links that the board recreates.

The partitions that can hold board-specific data on other Qualcomm
platforms were read on a board running this system (2026-12-08), counting
the bytes that are neither `0x00` nor `0xFF`:

| Partition                          | Size          | Content found                                                         |
| ---------------------------------- | ------------- | --------------------------------------------------------------------- |
| `devinfo`, `secdata`               | 4 KiB, 28 KiB | empty                                                                 |
| `qweslicstore_a`, `qweslicstore_b` | 256 KiB       | empty                                                                 |
| `dip`, `limits`, `limits-cdsp`     | up to 1 MiB   | empty                                                                 |
| `SYSFW_VERSION`, `recoveryinfo`    | 4 KiB         | empty                                                                 |
| `misc`                             | 1 MiB         | empty                                                                 |
| `apdp_b`                           | 256 KiB       | empty                                                                 |
| `apdp_a`                           | 256 KiB       | 113 KiB of what looks like leftover modem data from an earlier layout |
| `persist`                          | 30 MiB        | 10 KiB: an almost empty ext4 filesystem                               |
| `uefivarstore`                     | 512 KiB       | 834 bytes of UEFI variables                                           |
| `ddr_a`, `usb_fw`                  | 1 MiB         | about 3 KiB each, DDR training data                                   |

So on that board nothing outside LUN 5 looked unique to it. One board is
one sample; a board with licences or a debug policy installed at the
factory would differ in `qweslicstore` or `apdp`. The Nerves install does
not write any of these; it only touches `uefi_a`, `uefi_b` and the `system`
area of LUN 0.

### Not on the UFS partitions at all

These cannot be restored by any flashing:

| What                             | Why                                                                                                                       |
| -------------------------------- | ------------------------------------------------------------------------------------------------------------------------- |
| SysCon firmware and its settings | lives in a separate microcontroller that EDL does not reach; it can only be updated from stock Ubuntu                     |
| eSIM profiles                    | live in the eSIM chip; a deleted operator profile takes a new activation code to get back                                 |
| fuses and the RPMB area          | the processor's one-time fuses and the UFS chip's protected memory are built not to be reset; nothing here writes to them |
