defmodule Detchi.ProbeTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Detchi.Config.Probe, as: ProbeConfig
  alias Detchi.{Addresses, Probe}

  @moduletag :capture_log

  @addr {192, 0, 2, 1}

  # Stands for the Writer: passes the lines, the abandoned counts and the
  # dropped lines on to the test.
  defmodule FakeWriter do
    use GenServer

    def start_link(test), do: GenServer.start_link(__MODULE__, test)

    @impl true
    def init(test), do: {:ok, test}

    @impl true
    def handle_cast({:write, record, dropped}, test) do
      send(test, {:line, record})
      if dropped, do: send(test, {:dropped, dropped})
      {:noreply, test}
    end

    @impl true
    def handle_call({:abandoned, count, dropped}, _from, test) do
      send(test, {:abandoned, count})
      if dropped, do: send(test, {:dropped, dropped})
      {:reply, :ok, test}
    end
  end

  setup %{test: test} do
    table = Addresses.create(:"#{test}")
    {:ok, writer} = FakeWriter.start_link(self())
    %{table: table, writer: writer}
  end

  defp start_probe(ctx, measure, probe \\ [], opts \\ []) do
    probe =
      struct!(
        %ProbeConfig{name: "ping", protocol: :icmp, interval_ms: 100, timeout_ms: 50},
        probe
      )

    start_supervised!(
      {Probe,
       [target: "core1", probe: probe, writer: ctx.writer, table: ctx.table, measure: measure] ++
         opts}
    )
  end

  # Tells the test about each attempt, with the time on the monotonic
  # clock, and returns `result`.
  defp answering(result) do
    test = self()

    fn addr, probe ->
      send(test, {:attempt, addr, probe.name, System.monotonic_time(:millisecond)})
      Map.put(result, :ts, System.os_time(:microsecond))
    end
  end

  describe "times" do
    test "first_delay/3 waits for the next multiple of the interval plus the phase" do
      assert Probe.first_delay(120_000, 60_000, 0) == 0
      assert Probe.first_delay(120_001, 60_000, 0) == 59_999
      assert Probe.first_delay(120_000, 60_000, 1_500) == 1_500
      assert Probe.first_delay(121_500, 60_000, 1_500) == 0
      assert Probe.first_delay(122_000, 60_000, 1_500) == 59_500
    end

    test "next_due/3 adds the interval, and skips the times that have passed" do
      assert Probe.next_due(1_000, 1_000, 100) == 1_100
      assert Probe.next_due(1_000, 1_099, 100) == 1_100
      assert Probe.next_due(1_000, 1_100, 100) == 1_200
      assert Probe.next_due(1_000, 1_350, 100) == 1_400
      # A timer may fire a little early on the monotonic clock.
      assert Probe.next_due(1_000, 999, 100) == 1_100
    end

    test "phase/3 is within the interval and depends on the names" do
      phases =
        for target <- ~w(core1 sw1 sw2), probe <- ~w(ping ssh dns) do
          phase = Probe.phase(target, probe, 60_000)
          assert phase in 0..59_999
          assert phase == Probe.phase(target, probe, 60_000)
          phase
        end

      assert length(Enum.uniq(phases)) == 9
    end
  end

  test "attempts at the phase on the wall clock, in steps of the interval", ctx do
    # A wall clock that goes with the monotonic one. The real one may
    # step while the test runs (WSL2 steps it by hundreds of
    # milliseconds), which would move all the attempts off the phase.
    offset_ms = System.os_time(:millisecond) - System.monotonic_time(:millisecond)
    clock = fn -> System.monotonic_time(:microsecond) + offset_ms * 1000 end

    start_probe(ctx, answering(%{status: :ok, rtt_us: 10}), [interval_ms: 1_000, timeout_ms: 500],
      clock: clock
    )

    Addresses.put(ctx.table, "core1", @addr)
    phase = Probe.phase("core1", "ping", 1_000)

    times =
      for _ <- 1..3 do
        assert_receive {:attempt, @addr, "ping", t}, 2_000
        t + offset_ms
      end

    # Off the phase in either direction: the clocks are read in whole
    # milliseconds, and a busy test run can make an attempt late. A late
    # attempt does not move the ones after it.
    off = Enum.map(times, &abs(Integer.mod(&1 - phase + 500, 1_000) - 500))
    assert Enum.count(off, &(&1 < 50)) >= 2, "off the phase by #{inspect(off)} ms"
  end

  test "writes the line of an attempt, with the fields of the probe", ctx do
    Addresses.put(ctx.table, "core1", @addr)
    start_probe(ctx, answering(%{status: :ok, rtt_us: 10}))

    assert_receive {:line, record}, 500

    assert %{probe: "ping", protocol: :icmp, addr: @addr, status: :ok, rtt_us: 10, ts: ts} =
             record

    assert is_integer(ts)
  end

  test "does not measure a target that has not written start", ctx do
    start_probe(ctx, answering(%{status: :ok, rtt_us: 10}))
    refute_receive {:attempt, _, _, _}, 300

    Addresses.put(ctx.table, "core1", @addr)
    assert_receive {:attempt, @addr, _, _}, 300
  end

  test "writes the error of a host name that has never resolved, without an address", ctx do
    Addresses.put(ctx.table, "core1", {:unresolved, :nxdomain})
    start_probe(ctx, answering(%{status: :ok, rtt_us: 10}))

    assert_receive {:line, record}, 500
    assert %{probe: "ping", status: :error, error: {:resolve, :nxdomain}, addr: nil} = record
    refute_received {:attempt, _, _, _}
  end

  test "an Attempt that fails is written as internal, and the Probe goes on", ctx do
    Addresses.put(ctx.table, "core1", @addr)
    pid = start_probe(ctx, fn _, _ -> raise "boom" end)

    assert_receive {:line, %{status: :error, error: :internal, addr: @addr, ts: _}}, 500
    assert_receive {:line, %{status: :error, error: :internal}}, 500
    assert Process.alive?(pid)
  end

  test "an Attempt that is stuck is cut off and written as internal; the times in between are skipped",
       ctx do
    test = self()
    Addresses.put(ctx.table, "core1", @addr)

    pid =
      start_probe(ctx, fn _, _ ->
        send(test, {:stuck, self()})
        Process.sleep(:infinity)
      end)

    assert_receive {:stuck, attempt}, 500
    ref = Process.monitor(attempt)
    # The timeout (50ms) and the margin (1s).
    refute_receive {:line, _}, 900
    assert_receive {:line, %{status: :error, error: :internal}}, 500
    assert_receive {:DOWN, ^ref, _, _, :killed}
    refute_received {:stuck, _}
    assert Process.alive?(pid)
  end

  # An Attempt that waits for the test to give the ts of its line.
  defp waiting_for_ts do
    test = self()

    fn _, _ ->
      send(test, {:attempt, self()})

      receive do
        {:ts, ts} -> %{ts: ts, status: :ok, rtt_us: 10}
      end
    end
  end

  # Lets the next Attempt finish with `ts`. The Probe has written the line
  # of the Attempt before when the next one starts.
  defp finish_attempt(ts) do
    assert_receive {:attempt, attempt}, 500
    send(attempt, {:ts, ts})
  end

  test "while the Writer is behind, drops lines and hands the count over with the next line",
       ctx do
    Addresses.put(ctx.table, "core1", @addr)
    :sys.suspend(ctx.writer)
    start_probe(ctx, waiting_for_ts(), [], queue_limit: 2)

    # Lines 1 and 2 wait for the Writer; 3 and 4 are dropped, with one log.
    {attempt, log} =
      with_log(fn ->
        Enum.each(1..4, &finish_attempt/1)
        assert_receive {:attempt, attempt}, 500
        attempt
      end)

    # The log also holds what other async tests log at the same time
    # (the Writers of WriterTest drop lines too), so count only the Probe's.
    assert [_] = Regex.scan(~r{core1/ping: dropping lines}, log)
    assert log =~ "core1/ping: dropping lines: the Writer has 2 or more messages waiting"

    :sys.resume(ctx.writer)
    assert_receive {:line, %{ts: 1}}
    assert_receive {:line, %{ts: 2}}
    refute_received {:dropped, _}

    send(attempt, {:ts, 5})
    assert_receive {:line, %{ts: 5}}
    assert_received {:dropped, {2, 3, 4}}

    finish_attempt(6)
    assert_receive {:line, %{ts: 6}}
    refute_received {:dropped, _}
  end

  test "on shutdown, the dropped lines are handed over", ctx do
    Addresses.put(ctx.table, "core1", @addr)
    :sys.suspend(ctx.writer)
    start_probe(ctx, waiting_for_ts(), [], queue_limit: 1)

    finish_attempt(1)
    finish_attempt(2)
    assert_receive {:attempt, _}, 500
    :sys.resume(ctx.writer)
    :ok = stop_supervised({Probe, "ping"})

    assert_received {:line, %{ts: 1}}
    assert_received {:abandoned, 1}
    assert_received {:dropped, {1, 2, 2}}
    refute_received {:line, _}
  end

  test "on shutdown, an Attempt still waiting is cut off and counted", ctx do
    test = self()
    Addresses.put(ctx.table, "core1", @addr)

    start_probe(ctx, fn _, _ ->
      send(test, {:stuck, self()})
      Process.sleep(:infinity)
    end)

    assert_receive {:stuck, attempt}, 500
    ref = Process.monitor(attempt)
    :ok = stop_supervised({Probe, "ping"})

    assert_received {:abandoned, 1}
    assert_receive {:DOWN, ^ref, _, _, _}
    refute_received {:line, _}
  end

  test "on shutdown without an Attempt, nothing is counted", ctx do
    start_probe(ctx, answering(%{status: :ok, rtt_us: 10}))
    :ok = stop_supervised({Probe, "ping"})
    refute_received {:abandoned, _}
  end
end
