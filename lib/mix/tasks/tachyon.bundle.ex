defmodule Mix.Tasks.Tachyon.Bundle do
  @shortdoc "Build a flashable EDL bundle from the current firmware"

  @moduledoc """
  Turn the firmware built by `mix firmware` into a flashable EDL bundle for
  the Particle Tachyon — the first-install path over USB (in EDL mode),
  before the device has a network for `mix upload`.

  Run it from your Nerves app project with the Tachyon target set:

      MIX_TARGET=tachyon mix tachyon.bundle
      MIX_TARGET=tachyon mix tachyon.bundle --flash

  It finds the built `.fw` and the system's `u-boot-dtb.bin` for you, then
  runs `support/edl/build-bundle.sh` to assemble `<app>-bundle.zip`.

  ## Options

    * `--stock PATH`  a 1.2.x Tachyon OS `.zip`; defaults to the pinned
      release's RoW headless package in `~/.particle/downloads`, which
      `mix tachyon.stock` downloads
    * `--out PATH`    bundle output directory; defaults to next to the `.fw`
    * `--flash`       after building, run `particle flash --tachyon` (put the
      board in EDL first: hold power to red, keep holding to the yellow LED)
    * `--force`       with `--flash`: flash even when the board could not be
      recognised as one this bundle fits

  ## The check before flashing

  The bundle writes the bootloader at sector numbers taken from the stock
  package, not from the board, so on a board with another partition layout
  it would land in the wrong place. Before flashing, `--flash` therefore
  asks the board what is on it (`particle tachyon identify`) and

    * goes on when it reports Ubuntu 24.04, the layout of the 1.2.x releases;
    * stops when it reports another OS (Ubuntu 20.04, Android): put the board
      on the pinned stock release first (`mix tachyon.stock`);
    * stops when the OS cannot be told, which is also what a board that
      already runs Nerves looks like. `--force` goes on anyway.

  The check cannot tell the 1.2.x releases apart, and it does not compare
  sector numbers; it catches a board on the wrong generation of layout.

  Only the `OS Version` line counts, because it is read from the board. The
  `Image` line (for example `1.2.30 (headless)`) comes from the Particle
  cloud, from the last time stock Ubuntu reported in, and stays the same
  after Nerves is installed.
  """
  use Mix.Task

  @impl Mix.Task
  def run(argv) do
    {opts, _, _} =
      OptionParser.parse(argv,
        strict: [stock: :string, out: :string, flash: :boolean, force: :boolean]
      )

    app = Mix.Project.config()[:app] || Mix.raise("run this from your Nerves app project")

    fw = Path.join([Mix.Project.build_path(), "nerves", "images", "#{app}.fw"])

    unless File.exists?(fw) do
      Mix.raise("""
      firmware not found: #{fw}
      Build it first, e.g.:  MIX_TARGET=tachyon mix firmware
      """)
    end

    script =
      case Mix.Project.deps_paths()[:nerves_system_tachyon] do
        nil -> Mix.raise("nerves_system_tachyon is not a dependency of this project")
        root -> Path.join([root, "support", "edl", "build-bundle.sh"])
      end

    unless File.exists?(script), do: Mix.raise("not found: #{script}")

    stock = Path.expand(opts[:stock] || Mix.Tasks.Tachyon.Stock.package_path())

    unless File.exists?(stock) do
      Mix.raise("""
      stock OS package not found: #{stock}
      Download it:  mix tachyon.stock
      or pass one:  mix tachyon.bundle --stock <path-to.zip>
      """)
    end

    out = Path.expand(opts[:out] || Path.rootname(fw) <> "-bundle")

    Mix.shell().info("Building EDL bundle from #{Path.basename(fw)} ...")
    sh!("sh", [script, fw, stock, out])

    zip = out <> ".zip"

    if opts[:flash] do
      check_board!(opts[:force] || false)
      Mix.shell().info("Flashing #{Path.basename(zip)} — the board must be in EDL mode.")
      sh!("particle", ["flash", "--tachyon", zip])
    else
      Mix.shell().info("""

      Bundle ready: #{zip}
      Flash it with the board in EDL:

      particle flash --tachyon #{zip}

      (or re-run with --flash)
      """)
    end
  end

  defp check_board!(force?) do
    Mix.shell().info("Checking the board (it must be in EDL mode) ...")

    {output, status} = System.cmd("particle", ["tachyon", "identify"], stderr_to_stdout: true)
    Mix.shell().info(output)

    case {board_verdict(output, status), force?} do
      {:ok, _} ->
        :ok

      {{:refuse, reason}, _} ->
        Mix.raise("""
        Not flashing: #{reason}.
        This bundle fits a board on stock Tachyon OS #{Mix.Tasks.Tachyon.Stock.version()} \
        (Ubuntu 24.04). Put the board on it first: mix tachyon.stock
        """)

      {{:unknown, reason}, true} ->
        Mix.shell().info("#{reason}; flashing anyway because of --force.")

      {{:unknown, reason}, false} ->
        Mix.raise("""
        Not flashing: #{reason}.
        If the board already runs Nerves, or you know it is on stock Tachyon OS \
        #{Mix.Tasks.Tachyon.Stock.version()}, run again with --force.
        """)
    end
  end

  @doc """
  What the output of `particle tachyon identify` says about flashing.

  `:ok` for a board on the Ubuntu 24.04 layout, `{:refuse, reason}` for one
  on a layout the bundle does not fit, and `{:unknown, reason}` when the OS
  could not be told.
  """
  @spec board_verdict(String.t(), non_neg_integer()) ::
          :ok | {:refuse, String.t()} | {:unknown, String.t()}
  def board_verdict(output, status \\ 0) do
    os = Regex.run(~r/^OS Version:\s*(.+?)\s*$/m, output)

    cond do
      status != 0 ->
        {:unknown, "could not read the board (particle tachyon identify failed)"}

      match?([_, "Ubuntu 24.04"], os) ->
        :ok

      is_list(os) ->
        {:refuse, "the board reports #{Enum.at(os, 1)}, which has another partition layout"}

      true ->
        {:unknown, "the board did not report which OS is on it"}
    end
  end

  defp sh!(cmd, args) do
    case System.cmd(cmd, args, into: IO.stream(:stdio, :line), stderr_to_stdout: true) do
      {_, 0} -> :ok
      {_, code} -> Mix.raise("#{cmd} exited with #{code}")
    end
  end
end
