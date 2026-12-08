# EDL install

How a Nerves firmware gets onto a Tachyon, from the stock Ubuntu image, in
one flash — using the Qualcomm EDL (Emergency Download) path Particle's own
tooling uses. Targets the 1.2.x ("new-BP", boot chain XBL → UEFI → GRUB)
package line; the legacy U-Boot-in-XBL flow lives on the `legacy-1.1.x`
branch.

## How `particle flash --tachyon` works

The Particle CLI wraps Particle's fork of linux-msm `qdl`. In EDL mode the
board enumerates as USB `05c6:9008`; `qdl` uploads Qualcomm's programmer
`prog_firehose_ddr.elf` over Sahara, then feeds it firehose XML:
`rawprogram*.xml` (`<program>`/`<erase>` addressed by LUN
`physical_partition_number`, `start_sector` and `num_partition_sectors`,
4096-byte sectors) followed by `patch*.xml` (GPT header/CRC fix-ups). Firehose
does not know about GPT at all — it writes where it is told.

The CLI always passes `--storage ufs --serial <SN>` itself. Given a directory
or zip it reads `manifest.json` → `targets[0].qcm6490.edl.{base, firehose,
program_xml[], patch_xml[]}`, runs qdl with `--include <base>`, and programs
firehose, then every program XML, then every patch XML, in that order.

## What the Nerves bundle does

`make-bundle.sh` builds such a directory + zip from a firmware's images and
a stock package zip:

| where | what |
| --- | --- |
| LUN 6 `uefi_a` / `uefi_b` | `u-boot-uefi.elf`: u-boot-dtb.bin wrapped as an ELF at 0x9fb00000 (`bin2elf.exs`) and test-signed as image type `uefi` (`qtestsign`). XBL loads it exactly like the stock Qualcomm `uefi.elf`. Verified on hardware 2026-09-05. |
| LUN 0 GPT | `gpt_main0-nerves.bin` / `gpt_backup0-nerves.bin` (`gen-gpt0.exs`): stock p1-p3 (`efi`, `persist`, `misc`) copied byte for byte, then p4 uboot_env, p5 boot, p6 rootfs_a, p7 rootfs_b, p8 data. `patch0-nerves.xml` makes firehose fix the disk-size dependent fields (p8 end, backup header, CRCs) from `NUM_DISK_SECTORS`, so one bundle fits every UFS size. |
| LUN 0 p4-p8 | uboot-env.bin, kernel and DTB raw into the slot-A areas of p5, rootfs.squashfs into p6, 128 KiB of 0xff at the head of p7 and p8 (invalidate, as fwup's complete task does). |

Sectors are the fwup 512-byte offsets in `fwup_include/fwup-common.conf`
divided by 8. XBL (LUN 1/2), the firmware set on LUN 6 other than the two
uefi slots, and the modem NV on LUN 5 are never mentioned.

## Steps

1. Firmware images: a system artifact's `images/` dir, or the resources of
   a `mix firmware` .fw (`fwup -i fw.fw -m` lists them, `unzip` extracts
   `data/*`) plus the system's `u-boot-dtb.bin`.
2. A stock 1.2.x package zip (`particle tachyon download-package`, cached in
   `~/.particle/downloads/`). It supplies the firehose programmer, the base
   GPT/patch template and the uefi slot locations; none of its blobs are
   committed here.
3. `support/edl/make-bundle.sh <images> <stock zip> <out-dir>` → `<out-dir>.zip`
4. Put the Tachyon in EDL: unplug all power, reconnect USB-C (data to the
   host) and battery, hold the power button ~3 s until the LED blinks yellow.
   `particle tachyon identify` confirms it.
5. `particle flash --tachyon <out-dir>.zip` — logs land in
   `~/.particle/logs/tachyon_flash_*.log`.
6. The board resets and boots Nerves through our U-Boot.

Recovery, as always: `particle flash --tachyon <stock zip>` then
`particle tachyon restore` with the manufacturing backup. Putting the stock
UEFI back alone is a two-entry `rawprogram6.xml` with the stock `uefi.elf`.

Related tool: `particle-iot/tachyon-tools` (`bundle_partition_filter.py
list|validate|filter-in|filter-out`) lists and trims stock bundles without
unpacking them — handy for diffing the official layout between releases. Its
filters keep every patch XML, so it is not a way to build a LUN0-only bundle.

See [docs/storage-layout.md](../../docs/storage-layout.md) for what is on
each UFS LUN and where the Nerves partitions sit.
