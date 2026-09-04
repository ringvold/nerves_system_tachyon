#!/usr/bin/env python3
"""Generate the LUN 0 GPT images and patch XML for a Nerves EDL bundle.

Takes the stock 1.2.x package's gpt_main0.bin (tachyon-composer layout:
p1 efi, p2 persist, p3 misc, p4 system) and patch0.xml, keeps the first
three entries byte for byte, and replaces the stock `system` (p4) with the
Nerves layout from fwup_include/fwup-common.conf:

    4 uboot_env  139264-139519     5 boot     139520-172287
    6 rootfs_a   172288-303359     7 rootfs_b 303360-434431
    8 data       434432-(last usable)

Sector size is 4096 (UFS). Like the stock bundle, the images carry nominal
values for the disk-size dependent fields (last usable LBA, backup header
location, p8 end) and the emitted patch0 XML makes firehose rewrite them
from NUM_DISK_SECTORS at flash time, so one bundle fits every UFS size.

Usage: gen-gpt0.py <stock gpt_main0.bin> <stock patch0.xml> <out-dir>
Writes gpt_main0-nerves.bin (6 sectors), gpt_backup0-nerves.bin (5 sectors)
and patch0-nerves.xml into <out-dir>.
"""
import re
import struct
import sys
import uuid
import zlib
from pathlib import Path

SECTOR = 4096
ENTRY_SIZE = 128
NUM_ENTRIES = 32
NOMINAL_DISK_SECTORS = 30599168  # 128 GB unit; patched at flash time
HEADER_LEN = 92

TYPE_UBOOT_ENV = uuid.UUID("8DA63339-0007-60C0-C436-083AC8230908")
TYPE_ESP = uuid.UUID("EBD0A0A2-B9E5-4433-87C0-68B6B72699C7")
TYPE_LINUX = uuid.UUID("0FC63DAF-8483-4772-8E79-3D69D8477DE4")
# Namespace for the deterministic unique partition GUIDs of p4-p8
GUID_NS = uuid.UUID("6a6f2b1c-3d6e-4a19-9d1e-5d3f2a1b0c9e")

NERVES_PARTS = [
    # name, type, first LBA, last LBA
    ("uboot_env", TYPE_UBOOT_ENV, 139264, 139519),
    ("boot", TYPE_ESP, 139520, 172287),
    ("rootfs_a", TYPE_LINUX, 172288, 303359),
    ("rootfs_b", TYPE_LINUX, 303360, 434431),
    ("data", TYPE_LINUX, 434432, NOMINAL_DISK_SECTORS - 6),
]
KEEP_STOCK = 3  # p1-p3 (efi, persist, misc) are copied from the stock table


def entry(name, ptype, first, last):
    unique = uuid.uuid5(GUID_NS, name)
    return (
        ptype.bytes_le
        + unique.bytes_le
        + struct.pack("<QQQ", first, last, 0)
        + name.encode("utf-16le").ljust(72, b"\0")
    )


def header(current, backup, entries_lba, entries_crc, disk_guid, last_usable):
    body = struct.pack(
        "<8sIIII QQQQ 16s QIII",
        b"EFI PART", 0x00010000, HEADER_LEN, 0, 0,
        current, backup, 6, last_usable,
        disk_guid,
        entries_lba, NUM_ENTRIES, ENTRY_SIZE, entries_crc,
    )
    crc = zlib.crc32(body) & 0xFFFFFFFF
    body = body[:16] + struct.pack("<I", crc) + body[20:]
    return body.ljust(SECTOR, b"\0")


def main(stock_gpt, stock_patch, out_dir):
    stock = Path(stock_gpt).read_bytes()
    mbr = stock[:SECTOR]
    stock_hdr = stock[SECTOR:SECTOR + HEADER_LEN]
    disk_guid = stock_hdr[56:72]
    entries_lba = struct.unpack("<Q", stock_hdr[72:80])[0]
    assert entries_lba == 2, "unexpected stock entry array location"
    stock_entries = stock[entries_lba * SECTOR:entries_lba * SECTOR + NUM_ENTRIES * ENTRY_SIZE]
    stock_count = next(i for i in range(NUM_ENTRIES + 1)
                       if i == NUM_ENTRIES or stock_entries[i * ENTRY_SIZE:i * ENTRY_SIZE + 16] == b"\0" * 16)
    assert stock_count == KEEP_STOCK + 1, f"stock table has {stock_count} entries, expected {KEEP_STOCK + 1}"
    stock_name = stock_entries[KEEP_STOCK * ENTRY_SIZE + 56:KEEP_STOCK * ENTRY_SIZE + 128].decode("utf-16le").rstrip("\0")

    table = bytearray(NUM_ENTRIES * ENTRY_SIZE)
    table[:KEEP_STOCK * ENTRY_SIZE] = stock_entries[:KEEP_STOCK * ENTRY_SIZE]
    for i, (name, ptype, first, last) in enumerate(NERVES_PARTS):
        off = (KEEP_STOCK + i) * ENTRY_SIZE
        table[off:off + ENTRY_SIZE] = entry(name, ptype, first, last)
    table = bytes(table)
    entries_crc = zlib.crc32(table) & 0xFFFFFFFF

    n = NOMINAL_DISK_SECTORS
    primary = mbr + header(1, n - 1, 2, entries_crc, disk_guid, n - 6) + table.ljust(4 * SECTOR, b"\0")
    backup = table.ljust(4 * SECTOR, b"\0") + header(n - 1, 1, n - 5, entries_crc, disk_guid, n - 6)
    assert len(primary) == 6 * SECTOR and len(backup) == 5 * SECTOR

    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    (out / "gpt_main0-nerves.bin").write_bytes(primary)
    (out / "gpt_backup0-nerves.bin").write_bytes(backup)

    # The stock patch0.xml fixes up the ending LBA of its last partition
    # (entry N, ending-LBA field at (N-1)*128+40 of the entry array). Retarget
    # those patches to our last partition.
    stock_off = (stock_count - 1) * ENTRY_SIZE + 40
    last_idx = KEEP_STOCK + len(NERVES_PARTS)
    last_off = (last_idx - 1) * ENTRY_SIZE + 40
    patch = Path(stock_patch).read_text()
    assert f'byte_offset="{stock_off}"' in patch, f"stock patch0 has no last-partition patch at offset {stock_off}"
    patch = patch.replace(f'byte_offset="{stock_off}"', f'byte_offset="{last_off}"')
    patch = re.sub(rf"last partition \d+ '{re.escape(stock_name)}'", f"last partition {last_idx} 'data'", patch)
    patch = patch.replace("gpt_main0.bin", "gpt_main0-nerves.bin").replace("gpt_backup0.bin", "gpt_backup0-nerves.bin")
    (out / "patch0-nerves.xml").write_text(patch)
    print(f"wrote {out}/gpt_main0-nerves.bin, gpt_backup0-nerves.bin, patch0-nerves.xml "
          f"(entries {last_idx}, last-partition patch offset {last_off})")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])
