defmodule Detchi.EscriptTest do
  # Builds ./detchi and runs it, as it is shipped (docs/basic-design.md, 3).
  use ExUnit.Case, async: false

  @moduletag :escript

  @escript Path.expand("detchi")
  @sample Path.expand("test/fixtures/config/sample.yml")

  setup_all do
    {output, 0} = System.cmd("mix", ["escript.build"], stderr_to_stdout: true)
    assert output =~ "Generated escript"
    :ok
  end

  defp detchi(args, config) do
    System.cmd(@escript, args, env: [{"DETCHI_CONFIG", config}], stderr_to_stdout: true)
  end

  test "check-config exits with 0 for a valid config and 1 for an invalid one" do
    assert {"#{@sample}: ok (3 targets, 8 probes)\n", 0} == detchi(["check-config"], @sample)

    assert {"/nonexistent: error: cannot read the file (enoent)\n/nonexistent: 1 error\n", 1} ==
             detchi(["check-config"], "/nonexistent")
  end

  @tag :tmp_dir
  test "status exits with 0 when every target is ok and 1 when not", %{tmp_dir: dir} do
    config = Path.join(dir, "detchi.yml")

    File.write!(config, """
    data_dir: #{dir}/data
    targets: [{ name: t, host: 192.0.2.1, probes: [{ name: ping, protocol: icmp }] }]
    """)

    assert {"stale  t  never written" <> _, 1} = detchi(["status"], config)

    File.mkdir_p!(Path.join(dir, "data/t"))
    File.touch!(Path.join(dir, "data/t/t-#{Date.utc_today()}.jsonl"))
    assert {"ok     t  last " <> _, 0} = detchi(["status"], config)
    assert {"", 0} = detchi(["status", "-q"], config)
  end

  # Without +Q, the VM sizes its port table by `ulimit -n`: about 2 GB
  # under LimitNOFILE=infinity (docs/basic-design.md, 3).
  test "the escript sets the port limit of the VM" do
    [_shebang, _comment, emu_args | _] = @escript |> File.read!() |> String.split("\n", parts: 4)
    assert emu_args =~ ~r/^%%!.* \+Q 65536( |$)/
  end

  test "a usage error exits with 2" do
    assert {"Usage: detchi <command>" <> _, 2} = detchi(["bogus"], @sample)
  end

  # The escript starts nothing before main/1, and the events of Elixir's
  # Logger are dropped until logger is started (docs/basic-design.md, 4.1).
  @tag :tmp_dir
  test "run logs the warnings of the config at start", %{tmp_dir: dir} do
    config = Path.join(dir, "detchi.yml")

    File.write!(config, """
    data_dir: #{dir}/data
    targets:
      - name: t
        host: 127.0.0.1
        probes: [{ name: ntp, protocol: udp, service: ntp, interval: 2s }]
    """)

    port =
      Port.open({:spawn_executable, @escript}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        args: ["run"],
        env: [{~c"DETCHI_CONFIG", String.to_charlist(config)}]
      ])

    {:os_pid, os_pid} = Port.info(port, :os_pid)

    try do
      assert receive_until(port, "", "[warning]") =~
               "#{config}:5:66: warning: targets[0].probes[0].interval: interval is shorter than 8s"

      wait_started(dir)
    after
      System.cmd("kill", ["-TERM", Integer.to_string(os_pid)])
    end

    assert_receive {^port, {:exit_status, 0}}, 10_000
  end

  # The lock of data_dir is held by a child of the VM, which goes away
  # with the VM, SIGKILL included (docs/basic-design.md, 3).
  @tag :tmp_dir
  test "a second run on the same data_dir exits with 1", %{tmp_dir: dir} do
    config = Path.join(dir, "detchi.yml")

    File.write!(config, """
    data_dir: #{dir}/data
    targets: [{ name: t, host: 192.0.2.1, probes: [{ name: ssh, protocol: tcp, port: 22 }] }]
    """)

    {first, first_pid} = start_run(config)

    try do
      wait_started(dir)

      assert {"detchi: another detchi run is using #{dir}/data (#{dir}/data/.detchi.lock is locked)\n",
              1} == detchi(["run"], config)
    after
      System.cmd("kill", ["-KILL", Integer.to_string(first_pid)])
    end

    assert_receive {^first, {:exit_status, 137}}, 10_000

    {second, second_pid} = start_run(config)

    try do
      refute_receive {^second, {:exit_status, _}}, 2_000
    after
      System.cmd("kill", ["-TERM", Integer.to_string(second_pid)])
    end

    assert_receive {^second, {:exit_status, 0}}, 10_000
  end

  defp start_run(config) do
    port =
      Port.open({:spawn_executable, @escript}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        args: ["run"],
        env: [{~c"DETCHI_CONFIG", String.to_charlist(config)}]
      ])

    {:os_pid, os_pid} = Port.info(port, :os_pid)
    {port, os_pid}
  end

  # Collects the output of the port until a full line containing `text`
  # has come, or fails after 5 seconds.
  defp receive_until(port, acc, text) do
    receive do
      {^port, {:data, data}} ->
        acc = acc <> data

        if acc |> String.split("\n") |> Enum.drop(-1) |> Enum.any?(&(&1 =~ text)),
          do: acc,
          else: receive_until(port, acc, text)
    after
      5_000 -> flunk("no line with #{inspect(text)} in #{inspect(acc)}")
    end
  end

  # Waits until the Writer of target t has made its file, so that the
  # application has (all but) started: SIGTERM while run is still
  # starting is not what these tests are about. Fails after 10 seconds.
  defp wait_started(dir, tries \\ 200) do
    cond do
      Path.wildcard(Path.join(dir, "data/t/*.jsonl")) != [] ->
        :ok

      tries == 0 ->
        flunk("no record file in #{dir}/data/t")

      true ->
        Process.sleep(50)
        wait_started(dir, tries - 1)
    end
  end

  # No ICMP probes: run does not start without ICMP sockets, and a tag
  # would not keep these tests out, since `--include escript` wins over
  # an exclusion of :icmp (test/test_helper.exs). SNMP, which starts
  # snmpm, is kept.
  for signal <- ["TERM", "HUP"] do
    @tag :tmp_dir
    test "run keeps running and exits with 0 on SIG#{signal}", %{tmp_dir: dir} do
      config = Path.join(dir, "detchi.yml")

      File.write!(config, """
      data_dir: #{dir}/data
      credentials:
        v2c: { version: v2c, community: "s3cr3t-community" }
      targets:
        - name: t
          host: 192.0.2.1
          snmp: { credential: v2c }
          probes:
            - { name: ssh, protocol: tcp, port: 22 }
            - { name: uptime, protocol: snmp, oids: [1.3.6.1.2.1.1.3.0] }
      """)

      port =
        Port.open({:spawn_executable, @escript}, [
          :binary,
          :exit_status,
          :stderr_to_stdout,
          args: ["run"],
          env: [{~c"DETCHI_CONFIG", String.to_charlist(config)}]
        ])

      {:os_pid, os_pid} = Port.info(port, :os_pid)

      try do
        wait_started(dir)
        refute_receive {^port, {:exit_status, _}}, 2_000
      rescue
        error ->
          System.cmd("kill", ["-KILL", Integer.to_string(os_pid)])
          reraise error, __STACKTRACE__
      end

      {_, 0} = System.cmd("kill", ["-#{unquote(signal)}", Integer.to_string(os_pid)])
      assert_receive {^port, {:exit_status, 0}}, 10_000
    end
  end
end
