defmodule Mix.Tasks.Tachyon.Stock do
  @shortdoc "Get the stock Tachyon OS release this system is built against"

  @moduledoc """
  Download the exact stock Particle Tachyon OS package this Nerves system is
  built and tested against, and print how to put a board on it.

  A board has to run this release before Nerves is installed: the install
  replaces only part of the board and relies on the rest being what this
  release put there. See "Before you flash a board" in `HOWTO-build.md`.

      mix tachyon.stock
      mix tachyon.stock --region NA

  The package is fetched with the Particle CLI into `~/.particle/downloads`
  (about 3 GB) unless it is already there. `mix tachyon.bundle` uses the
  same file.

  ## Options

    * `--region REGION`  `RoW` (default) or `NA`, to match the board variant;
      it decides which modem firmware the package carries
    * `--no-download`    only print the commands
  """
  use Mix.Task

  @version "1.2.30"
  @distro "24.04"
  @variant "headless"
  @regions ~w(RoW NA)

  @doc "The stock OS release this system is pinned to"
  @spec version() :: String.t()
  def version(), do: @version

  @doc "Where the Particle CLI puts the pinned package for a region"
  @spec package_path(String.t()) :: Path.t()
  def package_path(region \\ "RoW") do
    Path.expand(
      "~/.particle/downloads/tachyon-ubuntu-#{@distro}-#{region}-#{@variant}-#{@version}.zip"
    )
  end

  @doc "The Particle CLI arguments that download the pinned package"
  @spec download_args(String.t()) :: [String.t()]
  def download_args(region \\ "RoW") do
    ~w(tachyon download-package --distro_version #{@distro} --variant #{@variant}) ++
      ~w(--region #{region} --version #{@version})
  end

  @impl Mix.Task
  def run(argv) do
    {opts, _, _} = OptionParser.parse(argv, strict: [region: :string, download: :boolean])

    region = opts[:region] || "RoW"

    unless region in @regions do
      Mix.raise(
        "unknown region #{inspect(region)}, expected one of: #{Enum.join(@regions, ", ")}"
      )
    end

    package = package_path(region)
    download = "particle " <> Enum.join(download_args(region), " ")

    cond do
      File.exists?(package) ->
        Mix.shell().info("Stock OS #{@version} (#{region}) is already downloaded.")

      Keyword.get(opts, :download, true) == false ->
        Mix.shell().info("Stock OS #{@version} (#{region}) is not downloaded yet.")

      System.find_executable("particle") == nil ->
        Mix.raise("""
        the Particle CLI (`particle`) is not installed.
        Install it (https://docs.particle.io/getting-started/developer-tools/cli/), then run:

            #{download}
        """)

      true ->
        Mix.shell().info("Downloading stock OS #{@version} (#{region}), about 3 GB ...")

        case System.cmd("particle", download_args(region), into: IO.stream(:stdio, :line)) do
          {_, 0} ->
            :ok

          {_, status} ->
            Mix.raise("`#{download}` failed (exit #{status}); try `particle login` first")
        end
    end

    Mix.shell().info("""

    This Nerves system is built against stock Tachyon OS #{@version} (Ubuntu #{@distro}).

    Package:   #{package}
    Download:  #{download}

    Before the first Nerves install, with the board in EDL mode (hold the
    power button until the LED is red, keep holding until it blinks yellow):

      1. Back up the board's factory data:
           particle tachyon backup --output-dir ~/tachyon-backups/#{Date.utc_today()}

      2. Put the board on stock OS #{@version}:
           particle tachyon setup --variant #{@variant} --version #{package}

      3. Let Ubuntu boot once and check that Wi-Fi and cellular work.
         Ubuntu may switch the active eSIM profile to the one the board
         shipped with; switch back afterwards if you use your own.

      4. Back in EDL mode, install Nerves from your app:
           MIX_TARGET=tachyon mix tachyon.bundle --flash

    Newer stock releases have the same partition layout up to 1.2.30 but are
    untested with this system; see HOWTO-build.md.
    """)
  end
end
