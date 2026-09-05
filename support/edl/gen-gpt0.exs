#!/usr/bin/env elixir
# Generate the LUN 0 GPT images and patch XML for a Nerves EDL bundle.
#
# Takes the stock 1.2.x package's gpt_main0.bin (tachyon-composer layout:
# p1 efi, p2 persist, p3 misc, p4 system) and patch0.xml, keeps the first
# three entries byte for byte, and replaces the stock `system` (p4) with the
# Nerves layout from fwup_include/fwup-common.conf:
#
#     4 uboot_env  139264-139519     5 boot     139520-172287
#     6 rootfs_a   172288-303359     7 rootfs_b 303360-434431
#     8 data       434432-(last usable)
#
# Sector size is 4096 (UFS). Like the stock bundle, the images carry nominal
# values for the disk-size dependent fields (last usable LBA, backup header
# location, p8 end) and the emitted patch0 XML makes firehose rewrite them
# from NUM_DISK_SECTORS at flash time, so one bundle fits every UFS size.
#
# Usage: gen-gpt0.exs <stock gpt_main0.bin> <stock patch0.xml> <out-dir>
# Writes gpt_main0-nerves.bin (6 sectors), gpt_backup0-nerves.bin (5 sectors)
# and patch0-nerves.xml into <out-dir>.
import Bitwise

defmodule Gpt do
  @sector 4096
  @entry_size 128
  @num_entries 32
  @nominal_disk_sectors 30_599_168
  @header_len 92
  @keep_stock 3

  @type_uboot_env "8DA63339-0007-60C0-C436-083AC8230908"
  @type_esp "EBD0A0A2-B9E5-4433-87C0-68B6B72699C7"
  @type_linux "0FC63DAF-8483-4772-8E79-3D69D8477DE4"
  @guid_ns "6a6f2b1c-3d6e-4a19-9d1e-5d3f2a1b0c9e"

  # name, type, first LBA, last LBA
  def nerves_parts do
    [
      {"uboot_env", @type_uboot_env, 139_264, 139_519},
      {"boot", @type_esp, 139_520, 172_287},
      {"rootfs_a", @type_linux, 172_288, 303_359},
      {"rootfs_b", @type_linux, 303_360, 434_431},
      {"data", @type_linux, 434_432, @nominal_disk_sectors - 6}
    ]
  end

  # "8DA63339-0007-60C0-C436-083AC8230908" -> 16 big-endian bytes
  defp guid_be(str), do: str |> String.replace("-", "") |> Base.decode16!(case: :mixed)

  # UUID.bytes_le: little-endian time_low/mid/hi, then the last 8 bytes as-is
  defp bytes_le(<<a::binary-4, b::binary-2, c::binary-2, rest::binary-8>>) do
    rev(a) <> rev(b) <> rev(c) <> rest
  end

  defp rev(bin), do: bin |> :binary.bin_to_list() |> Enum.reverse() |> :binary.list_to_bin()

  # uuid5(namespace, name): SHA1(ns_bytes + name), first 16 bytes, version 5, RFC variant
  defp uuid5(ns_be, name) do
    <<b0, b1, b2, b3, b4, b5, b6, b7, b8, rest::binary-7, _::binary>> =
      :crypto.hash(:sha, ns_be <> name)

    b6 = b6 &&& 0x0F ||| 0x50
    b8 = b8 &&& 0x3F ||| 0x80
    <<b0, b1, b2, b3, b4, b5, b6, b7, b8, rest::binary>>
  end

  defp utf16le(name), do: for(<<c <- name>>, into: <<>>, do: <<c::little-16>>)
  defp pad(bin, n), do: bin <> <<0::size((n - byte_size(bin)) * 8)>>

  defp entry(name, ptype, first, last) do
    ptype_le = bytes_le(guid_be(ptype))
    unique_le = bytes_le(uuid5(guid_be(@guid_ns), name))
    ptype_le <> unique_le <>
      <<first::little-64, last::little-64, 0::little-64>> <>
      pad(utf16le(name), 72)
  end

  defp header(current, backup, entries_lba, entries_crc, disk_guid, last_usable) do
    body =
      "EFI PART" <>
        <<0x00010000::little-32, @header_len::little-32, 0::little-32, 0::little-32,
          current::little-64, backup::little-64, 6::little-64, last_usable::little-64>> <>
        disk_guid <>
        <<entries_lba::little-64, @num_entries::little-32, @entry_size::little-32,
          entries_crc::little-32>>

    crc = :erlang.crc32(body)
    with_crc = binary_part(body, 0, 16) <> <<crc::little-32>> <> binary_part(body, 20, byte_size(body) - 20)
    pad(with_crc, @sector)
  end

  def run(stock_gpt, stock_patch, out_dir) do
    stock = File.read!(stock_gpt)
    mbr = binary_part(stock, 0, @sector)
    stock_hdr = binary_part(stock, @sector, @header_len)
    disk_guid = binary_part(stock_hdr, 56, 16)
    <<entries_lba::little-64>> = binary_part(stock_hdr, 72, 8)
    2 = entries_lba

    stock_entries = binary_part(stock, entries_lba * @sector, @num_entries * @entry_size)
    stock_count = count_entries(stock_entries, 0)
    ^stock_count = @keep_stock + 1

    stock_name =
      stock_entries
      |> binary_part(@keep_stock * @entry_size + 56, 72)
      |> utf16le_decode()

    kept = binary_part(stock_entries, 0, @keep_stock * @entry_size)
    nerves = for {name, ptype, first, last} <- nerves_parts(), into: <<>>, do: entry(name, ptype, first, last)
    table = pad(kept <> nerves, @num_entries * @entry_size)
    entries_crc = :erlang.crc32(table)

    n = @nominal_disk_sectors
    primary = mbr <> header(1, n - 1, 2, entries_crc, disk_guid, n - 6) <> pad(table, 4 * @sector)
    backup = pad(table, 4 * @sector) <> header(n - 1, 1, n - 5, entries_crc, disk_guid, n - 6)
    true = byte_size(primary) == 6 * @sector
    true = byte_size(backup) == 5 * @sector

    File.mkdir_p!(out_dir)
    File.write!(Path.join(out_dir, "gpt_main0-nerves.bin"), primary)
    File.write!(Path.join(out_dir, "gpt_backup0-nerves.bin"), backup)

    stock_off = (stock_count - 1) * @entry_size + 40
    last_idx = @keep_stock + length(nerves_parts())
    last_off = (last_idx - 1) * @entry_size + 40

    patch = File.read!(stock_patch)
    true = String.contains?(patch, ~s(byte_offset="#{stock_off}"))

    patch =
      patch
      |> String.replace(~s(byte_offset="#{stock_off}"), ~s(byte_offset="#{last_off}"))
      |> then(&Regex.replace(~r/last partition \d+ '#{Regex.escape(stock_name)}'/, &1, "last partition #{last_idx} 'data'"))
      |> String.replace("gpt_main0.bin", "gpt_main0-nerves.bin")
      |> String.replace("gpt_backup0.bin", "gpt_backup0-nerves.bin")

    File.write!(Path.join(out_dir, "patch0-nerves.xml"), patch)
    IO.puts(
      "wrote #{out_dir}/gpt_main0-nerves.bin, gpt_backup0-nerves.bin, patch0-nerves.xml " <>
        "(entries #{last_idx}, last-partition patch offset #{last_off})"
    )
  end

  # first index whose 16-byte type GUID is all zero (or @num_entries)
  defp count_entries(_entries, i) when i == @num_entries, do: i
  defp count_entries(entries, i) do
    case binary_part(entries, i * @entry_size, 16) do
      <<0::128>> -> i
      _ -> count_entries(entries, i + 1)
    end
  end

  defp utf16le_decode(bin) do
    for(<<c::little-16 <- bin>>, c != 0, into: <<>>, do: <<c::utf8>>)
  end
end

case System.argv() do
  [gpt, patch, out] -> Gpt.run(gpt, patch, out)
  _ ->
    IO.puts(:stderr, "usage: gen-gpt0.exs <stock gpt_main0.bin> <stock patch0.xml> <out-dir>")
    System.halt(1)
end
