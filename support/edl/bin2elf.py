#!/usr/bin/env python3
"""Wrap a raw AArch64 binary in a minimal ELF64 the Qualcomm XBL can load.

Used to present u-boot-dtb.bin as the "UEFI" image on the 1.2.x (new-BP)
Tachyon firmware, where XBL loads uefi.elf from the uefi_a/b partitions on
LUN 6 and jumps to its entry point. The stock uefi.elf is a single PT_LOAD
at 0x9fb00000; we mirror that so XBL's address checks behave the same. The
result still needs a Qualcomm hash segment + test signature:
    qtestsign.py -v6 uefi -o u-boot-uefi.elf <this output>

Usage: bin2elf.py <in.bin> <out.elf> [load-address]   (default 0x9fb00000)
"""
import struct
import sys

PAGE = 0x1000


def main(src, dst, load_addr=0x9FB00000):
    data = open(src, "rb").read()
    ehdr_size, phdr_size = 64, 56
    e_ident = b"\x7fELF" + bytes([2, 1, 1, 0]) + b"\0" * 8  # ELF64, LE, SYSV
    ehdr = e_ident + struct.pack(
        "<HHIQQQIHHHHHH",
        2,            # e_type EXEC
        183,          # e_machine AArch64
        1,            # e_version
        load_addr,    # e_entry
        ehdr_size,    # e_phoff
        0,            # e_shoff
        0,            # e_flags
        ehdr_size, phdr_size, 1,  # ehsize, phentsize, phnum
        0, 0, 0,      # shentsize, shnum, shstrndx
    )
    phdr = struct.pack(
        "<IIQQQQQQ",
        1,            # PT_LOAD
        7,            # PF_R | PF_W | PF_X
        PAGE,         # p_offset
        load_addr, load_addr,
        len(data), len(data),
        PAGE,         # p_align
    )
    header = (ehdr + phdr).ljust(PAGE, b"\0")
    open(dst, "wb").write(header + data)
    print(f"wrote {dst}: PT_LOAD {len(data)} bytes at {load_addr:#x}, entry {load_addr:#x}")


if __name__ == "__main__":
    if len(sys.argv) not in (3, 4):
        sys.exit(__doc__)
    addr = int(sys.argv[3], 0) if len(sys.argv) == 4 else 0x9FB00000
    main(sys.argv[1], sys.argv[2], addr)
