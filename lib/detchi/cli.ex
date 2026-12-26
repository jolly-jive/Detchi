defmodule Detchi.CLI do
  @moduledoc """
  The escript entry point: `detchi <command>` (docs/basic-design.md, 3).

  The escript is built with `app: nil`, so nothing is started before
  `main/1`; only `detchi run` starts the application.

  Crash dumps are not written unless `ERL_CRASH_DUMP_SECONDS` is set:
  they hold the heaps of processes, and so the credentials of the config
  (docs/basic-design.md, 3). It is set at run time rather than with
  `-env` in the escript, which would win over the one of the user.

  Every command first checks that Erlang/OTP is 28 or later, as
  docs/basic-design.md (3) requires: an older one would get through
  `detchi run`, and fail only when a module it lacks is first called
  (`zstd`, when the first file is compressed). An escript built on a
  newer OTP than the one it runs on does not get as far as `main/1`: its
  modules fail to load.
  """

  alias Detchi.CLI.{CheckConfig, Run, Status}
  alias Detchi.Config.Issue

  @min_otp 28

  @usage """
  Usage: detchi <command>

  Commands:
    run            Run as a service, recording measurements
    check-config   Check the config file and exit
      --fingerprints   Also print the config fingerprint of each target
                       and the canonical JSON it is taken of
    status         Print when each target was last written, and exit
                   with 1 if one is stale
      -q             Print only the stale targets

  Options:
    -h, --help     Show this help
    --version      Show the version

  The config file is $DETCHI_CONFIG, or /etc/detchi/detchi.yml.
  """

  @spec main([String.t()]) :: no_return()
  def main(argv) do
    unless System.get_env("ERL_CRASH_DUMP_SECONDS"),
      do: System.put_env("ERL_CRASH_DUMP_SECONDS", "0")

    case check_otp() do
      :ok ->
        System.halt(run(argv))

      {:error, message} ->
        IO.puts(:stderr, "detchi: #{message}")
        System.halt(1)
    end
  end

  @doc false
  @spec check_otp(charlist()) :: :ok | {:error, String.t()}
  def check_otp(release \\ :erlang.system_info(:otp_release)) do
    if List.to_integer(release) >= @min_otp,
      do: :ok,
      else: {:error, "Erlang/OTP #{@min_otp} or later is needed; this is OTP #{release}"}
  end

  @doc "Runs a command and returns the exit status."
  @spec run([String.t()]) :: non_neg_integer()
  def run(argv) do
    case argv do
      ["run"] ->
        Run.run()

      ["check-config"] ->
        CheckConfig.run()

      ["check-config", "--fingerprints"] ->
        CheckConfig.run(fingerprints: true)

      ["status"] ->
        Status.run()

      ["status", "-q"] ->
        Status.run(quiet: true)

      [help] when help in ["-h", "--help"] ->
        IO.write(@usage)
        0

      ["--version"] ->
        IO.puts("detchi #{Detchi.version()}")
        0

      _ ->
        IO.write(:stderr, @usage)
        2
    end
  end

  @doc false
  def count(list, noun) when is_list(list), do: count(length(list), noun)
  def count(1, noun), do: "1 #{noun}"
  def count(n, noun), do: "#{n} #{noun}s"

  @doc false
  def print_issues(issues, file, device) do
    Enum.each(issues, &IO.puts(device, Issue.format(&1, file)))
  end
end
