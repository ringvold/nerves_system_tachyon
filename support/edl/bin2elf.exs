#!/usr/bin/env elixir
# Wrap a raw AArch64 binary in a minimal ELF64 the Qualcomm XBL can load.
#
# Used to present u-boot-dtb.bin as the "UEFI" image on the 1.2.x (new-BP)
# Tachyon firmware, where XBL loads uefi.elf from the uefi_a/b partitions on
# LUN 6 and jumps to its entry point. The stock uefi.elf is a single PT_LOAD
# at 0x9fb00000; we mirror that so XBL's address checks behave the same. The
# result still needs a Qualcomm hash segment + test signature:
#     qtestsign.py -v6 uefi -o u-boot-uefi.elf <this output>
#
# Usage: bin2elf.exs <in.bin> <out.elf> [load-address]   (default 0x9fb00000)

defmodule Bin2Elf do
  @page 0x1000
  @ehdr_size 64
  @phdr_size 56

  def build(data, load_addr) do
    e_ident = <<0x7F, "ELF", 2, 1, 1, 0, 0::64>>

    ehdr =
      e_ident <>
        <<
          2::little-16,           # e_type EXEC
          183::little-16,         # e_machine AArch64
          1::little-32,           # e_version
          load_addr::little-64,   # e_entry
          @ehdr_size::little-64,  # e_phoff
          0::little-64,           # e_shoff
          0::little-32,           # e_flags
          @ehdr_size::little-16,  # e_ehsize
          @phdr_size::little-16,  # e_phentsize
          1::little-16,           # e_phnum
          0::little-16,           # e_shentsize
          0::little-16,           # e_shnum
          0::little-16            # e_shstrndx
        >>

    size = byte_size(data)

    phdr =
      <<
        1::little-32,             # PT_LOAD
        7::little-32,             # PF_R | PF_W | PF_X
        @page::little-64,         # p_offset
        load_addr::little-64,     # p_vaddr
        load_addr::little-64,     # p_paddr
        size::little-64,          # p_filesz
        size::little-64,          # p_memsz
        @page::little-64          # p_align
      >>

    header = ehdr <> phdr
    pad = @page - byte_size(header)
    header <> <<0::size(pad * 8)>> <> data
  end
end

case System.argv() do
  [src, dst | rest] ->
    load_addr =
      case rest do
        [addr] -> if String.starts_with?(addr, "0x"), do: String.to_integer(String.trim_leading(addr, "0x"), 16), else: String.to_integer(addr)
        [] -> 0x9FB00000
      end

    data = File.read!(src)
    File.write!(dst, Bin2Elf.build(data, load_addr))

    IO.puts(
      "wrote #{dst}: PT_LOAD #{byte_size(data)} bytes at 0x#{String.downcase(Integer.to_string(load_addr, 16))}, " <>
        "entry 0x#{String.downcase(Integer.to_string(load_addr, 16))}"
    )

  _ ->
    IO.puts(:stderr, "usage: bin2elf.exs <in.bin> <out.elf> [load-address]")
    System.halt(1)
end
