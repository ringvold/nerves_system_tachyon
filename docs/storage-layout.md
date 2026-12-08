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

The IMEI, the RF calibration and the modem's stored state. It is unique to
each board and cannot be downloaded from Particle; this is what
`particle tachyon backup` copies. Nothing in the install or update path
writes here.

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

## What can be put back

| What                   | How to put it back                                                                                                  |
| ---------------------- | ------------------------------------------------------------------------------------------------------------------- |
| LUN 0 to 4 and LUN 6   | `particle tachyon factory-restore` rewrites them from Particle's package                                            |
| LUN 5                  | only from your own backup (`particle tachyon restore`)                                                              |
| the division into LUNs | set at provisioning; changing it wrongly is one of the few ways to damage a board for good. Nothing here touches it |

EDL mode, which all of these go through, is in the processor's ROM and is
not stored on the flash at all.
