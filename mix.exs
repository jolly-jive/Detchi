defmodule Detchi.MixProject do
  use Mix.Project

  def project do
    [
      app: :detchi,
      version: "0.2.5",
      elixir: "~> 1.19",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      escript: escript(),
      aliases: aliases(),
      dialyzer: dialyzer()
    ]
  end

  def application do
    [
      extra_applications: [:logger, :crypto, :snmp],
      mod: {Detchi.Application, []}
    ]
  end

  defp deps do
    [
      {:yamerl, "~> 0.10"},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false}
    ]
  end

  # app: nil keeps the escript from starting :detchi before main/1;
  # only `detchi run` starts the application (docs/basic-design.md, 3).
  #
  # +Q: without it, the VM sizes its port table by `ulimit -n`, up to
  # 2^27 ports. Where that limit is huge (LimitNOFILE=infinity of
  # containerd gives 1073741816), every start of the VM takes about 2 GB.
  # Detchi uses few ports (stdio, inet_gethost, the UDP of snmpm, the
  # discovery of SNMPv3 engine IDs): its sockets are :socket, and its
  # files prim_file, neither of them ports. 65536 is the default of the
  # VM under a smaller `ulimit -n`. ERL_FLAGS and ERL_ZFLAGS, given
  # after these arguments, can still set +Q (docs/basic-design.md, 3).
  defp escript do
    [main_module: Detchi.CLI, name: "detchi", app: nil, emu_args: "+Q 65536"]
  end

  # Both PLTs, of Erlang and Elixir and of the project, in one directory,
  # which the workflow caches (.github/workflows/test.yml). Their names
  # carry the versions of Erlang and Elixir.
  defp dialyzer do
    [plt_core_path: "_build/plts", plt_local_path: "_build/plts"]
  end

  # Tests start the application themselves, as `detchi run` does.
  defp aliases do
    [test: "test --no-start"]
  end
end
