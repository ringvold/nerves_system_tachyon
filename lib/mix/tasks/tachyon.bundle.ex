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

    * `--stock PATH`  a 1.2.x Tachyon OS `.zip`; defaults to the 1.2.24
      headless package in `~/.particle/downloads`
    * `--out PATH`    bundle output directory; defaults to next to the `.fw`
    * `--flash`       after building, run `particle flash --tachyon` (put the
      board in EDL first: hold power to red, keep holding to the yellow LED)
  """
  use Mix.Task

  @default_stock "~/.particle/downloads/tachyon-ubuntu-24.04-RoW-headless-1.2.24.zip"

  @impl Mix.Task
  def run(argv) do
    {opts, _, _} =
      OptionParser.parse(argv, strict: [stock: :string, out: :string, flash: :boolean])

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

    stock = Path.expand(opts[:stock] || @default_stock)

    unless File.exists?(stock) do
      Mix.raise("""
      stock OS package not found: #{stock}
      Download it:  particle tachyon download-package --region RoW --variant headless
      or pass one:  mix tachyon.bundle --stock <path-to.zip>
      """)
    end

    out = Path.expand(opts[:out] || Path.rootname(fw) <> "-bundle")

    Mix.shell().info("Building EDL bundle from #{Path.basename(fw)} ...")
    sh!("sh", [script, fw, stock, out])

    zip = out <> ".zip"

    if opts[:flash] do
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

  defp sh!(cmd, args) do
    case System.cmd(cmd, args, into: IO.stream(:stdio, :line), stderr_to_stdout: true) do
      {_, 0} -> :ok
      {_, code} -> Mix.raise("#{cmd} exited with #{code}")
    end
  end
end
