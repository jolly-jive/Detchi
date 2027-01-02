defmodule Detchi.SnmpTest do
  # snmp is one application for the whole VM.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  require Record

  alias Detchi.Config.{Credential, Probe, Target}
  alias Detchi.{Addresses, Snmp}
  alias Detchi.Snmp.Filter

  @hrl "snmp/include/snmp_types.hrl"

  # snmp_types.hrl defines message under an ifdef; this is the v1 and v2c
  # form, whose header is the community.
  Record.defrecordp(:message, [:version, :vsn_hdr, :data])
  Record.defrecordp(:pdu, Record.extract(:pdu, from_lib: @hrl))
  Record.defrecordp(:varbind, Record.extract(:varbind, from_lib: @hrl))

  @moduletag :capture_log

  @community "s3cr3t-community"
  # Credentials are made in the tests (cred/2): the secrets are held in
  # functions, which cannot be put in module attributes.
  @credential [name: "campus-v2c", version: :v2c, community: @community]
  @wrong [name: "wrong", version: :v2c, community: "wr0ng-community"]

  @agent_engine_id ~c"agent"
  @user "detchi-v3-user"
  @auth_pass "s3cr3t-auth-pass"
  @priv_pass "s3cr3t-priv-pass"

  @auth_priv [
    name: "ap",
    version: :v3,
    user: @user,
    auth: :sha,
    auth_pass: @auth_pass,
    priv: :aes128,
    priv_pass: @priv_pass
  ]
  @auth_no_priv [
    name: "an",
    version: :v3,
    user: @user <> "-an",
    auth: :sha256,
    auth_pass: @auth_pass
  ]
  @no_auth_no_priv [name: "nn", version: :v3, user: @user <> "-nn"]
  @md5_des [
    name: "md",
    version: :v3,
    user: @user <> "-md",
    auth: :md5,
    auth_pass: @auth_pass,
    priv: :des,
    priv_pass: @priv_pass
  ]

  @usm_stats_unknown_user_names [1, 3, 6, 1, 6, 3, 15, 1, 1, 3, 0]
  @usm_stats_unknown_engine_ids [1, 3, 6, 1, 6, 3, 15, 1, 1, 4, 0]
  @usm_stats_wrong_digests [1, 3, 6, 1, 6, 3, 15, 1, 1, 5, 0]
  @usm_stats_decryption_errors [1, 3, 6, 1, 6, 3, 15, 1, 1, 6, 0]

  @sys_descr [1, 3, 6, 1, 2, 1, 1, 1, 0]
  @sys_uptime [1, 3, 6, 1, 2, 1, 1, 3, 0]
  # A long sysDescr makes a reply of a few of them too big for the
  # agent, which takes 484 bytes.
  @descr String.duplicate("d", 200)

  @probe %Probe{
    name: "uptime",
    protocol: :snmp,
    interval_ms: 60_000,
    timeout_ms: 1000,
    oids: [@sys_uptime]
  }

  # An agent of OTP (snmpa) in the VM of the tests, on loopback, with
  # the manager configured by Detchi.Snmp (docs/basic-design.md, 9.6).
  setup_all do
    dir = Path.join(System.tmp_dir!(), "detchi-snmp-test-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    {:ok, manager_dir} = Snmp.configure(dir)
    port = free_port()
    agent_dir = Path.join(dir, "agent")
    write_agent_config(agent_dir, port)

    Application.put_env(:snmp, :agent,
      config: [dir: String.to_charlist(agent_dir), force_load: true],
      db_dir: String.to_charlist(Path.join(agent_dir, "db")),
      agent_verbosity: :silence
    )

    {:ok, _} = Application.ensure_all_started(:snmp)
    :ok = Snmp.register_user()

    on_exit(fn ->
      Application.stop(:snmp)
      File.rm_rf!(dir)
    end)

    %{port: port, manager_dir: manager_dir}
  end

  # A test starts with no sender taken in. The rows of earlier tests stay
  # otherwise, and a port they used, given again by the OS to a socket of
  # this test, would be taken in.
  setup do
    :ets.delete_all_objects(Filter)
    :ok
  end

  defp free_port do
    {:ok, socket} = :gen_udp.open(0, ip: {127, 0, 0, 1})
    {:ok, port} = :inet.port(socket)
    :gen_udp.close(socket)
    port
  end

  defp write_agent_config(dir, port) do
    File.mkdir_p!(Path.join(dir, "db"))
    conf = String.to_charlist(dir)

    :ok =
      :snmpa_conf.write_agent_config(conf, [
        :snmpa_conf.agent_entry(
          :intAgentTransports,
          [
            {:transportDomainUdpIpv4, {127, 0, 0, 1}},
            {:transportDomainUdpIpv6, {0, 0, 0, 0, 0, 0, 0, 1}}
          ]
        ),
        :snmpa_conf.agent_entry(:intAgentUDPPort, port),
        :snmpa_conf.agent_entry(:snmpEngineID, @agent_engine_id),
        :snmpa_conf.agent_entry(:snmpEngineMaxMessageSize, 484)
      ])

    :ok =
      :snmpa_conf.write_standard_config(conf, [
        {:sysDescr, String.to_charlist(@descr)},
        {:sysObjectID, [1, 3, 6, 1, 4, 1, 193, 19]},
        {:sysContact, ~c""},
        {:sysName, ~c"agent"},
        {:sysLocation, ~c""},
        {:sysServices, 72},
        {:snmpEnableAuthenTraps, :disabled}
      ])

    community = String.to_charlist(@community)
    :ok = :snmpa_conf.write_community_config(conf, [{community, community, ~c"all", ~c"", ~c""}])

    users =
      Enum.map(
        [@auth_priv, @auth_no_priv, @no_auth_no_priv, @md5_des],
        &String.to_charlist(&1[:user])
      ) ++ Enum.map(["-wk", "-wp"], &String.to_charlist(@user <> &1))

    :ok =
      :snmpa_conf.write_vacm_config(
        conf,
        [
          {:vacmSecurityToGroup, :v2c, ~c"all", ~c"all"},
          {:vacmAccess, ~c"all", ~c"", :any, :noAuthNoPriv, :exact, ~c"all", ~c"", ~c"all"},
          {:vacmViewTreeFamily, ~c"all", [1, 3, 6, 1], :included, :null}
        ] ++ Enum.map(users, &{:vacmSecurityToGroup, :usm, &1, ~c"all"})
      )

    :ok = :snmpa_conf.write_context_config(conf, [~c""])
    :ok = :snmpa_conf.write_usm_config(conf, Enum.map(users, &usm_entry/1))
    :ok = :snmpa_conf.write_notify_config(conf, [])
    :ok = :snmpa_conf.write_target_addr_config(conf, [])
    :ok = :snmpa_conf.write_target_params_config(conf, [])
  end

  # The agent's users, with keys made as an operator would, by hand.
  defp usm_entry(user) do
    key = &:snmp.passwd2localized_key(&1, String.to_charlist(&2), @agent_engine_id)

    {auth, auth_key, priv, priv_key} =
      case to_string(user) do
        name when name in [@user, @user <> "-wk", @user <> "-wp"] ->
          {:usmHMACSHAAuthProtocol, key.(:sha, @auth_pass), :usmAesCfb128Protocol,
           Enum.take(key.(:sha, @priv_pass), 16)}

        @user <> "-an" ->
          {:usmHMAC192SHA256AuthProtocol, key.(:sha256, @auth_pass), :usmNoPrivProtocol, ~c""}

        @user <> "-nn" ->
          {:usmNoAuthProtocol, ~c"", :usmNoPrivProtocol, ~c""}

        @user <> "-md" ->
          {:usmHMACMD5AuthProtocol, key.(:md5, @auth_pass), :usmDESPrivProtocol,
           Enum.take(key.(:md5, @priv_pass), 16)}
      end

    {@agent_engine_id, user, user, :zeroDotZero, auth, ~c"", ~c"", priv, ~c"", ~c"", ~c"",
     auth_key, priv_key}
  end

  # Each test registers targets of its own name.
  defp name(test, suffix \\ ""), do: "t#{:erlang.phash2(test)}#{suffix}"

  defp snmp(ctx, credential \\ cred(@credential)), do: %{credential: credential, port: ctx.port}

  defp cred(fields, changes \\ []), do: Credential.new(Keyword.merge(fields, changes))

  describe "configure/1" do
    test "writes the config of the manager to a directory of its own", ctx do
      assert Path.basename(ctx.manager_dir) =~ ~r/\Adetchi-#{System.pid()}-[a-z2-7]{16}\z/
      assert Bitwise.band(File.stat!(ctx.manager_dir).mode, 0o777) == 0o700
      assert File.exists?(Path.join(ctx.manager_dir, "manager.conf"))
      manager = Application.fetch_env!(:snmp, :manager)
      assert Keyword.fetch!(manager, :restart_type) == :permanent
      assert Keyword.fetch!(manager, :net_if) == [options: [filter: [module: Filter]]]
    end
  end

  describe "mkdir_private/1" do
    @describetag :tmp_dir

    test "makes a directory of mode 0700", %{tmp_dir: tmp_dir} do
      dir = Path.join(tmp_dir, "new")
      assert Snmp.mkdir_private(dir) == :ok
      assert Bitwise.band(File.stat!(dir).mode, 0o777) == 0o700
    end

    test "fails on a directory there already, and leaves it", %{tmp_dir: tmp_dir} do
      dir = Path.join(tmp_dir, "there")
      File.mkdir!(dir)
      File.write!(Path.join(dir, "manager.conf"), "theirs")
      assert Snmp.mkdir_private(dir) == {:error, "cannot create #{dir} (eexist)"}
      assert File.read!(Path.join(dir, "manager.conf")) == "theirs"
    end

    test "fails on a symlink there already", %{tmp_dir: tmp_dir} do
      dir = Path.join(tmp_dir, "link")
      File.mkdir!(Path.join(tmp_dir, "target"))
      File.ln_s!("target", dir)
      assert Snmp.mkdir_private(dir) == {:error, "cannot create #{dir} (eexist)"}
    end
  end

  describe "measure/3" do
    test "an answer is ok, with the varbinds, the address and the port", ctx do
      target = name(ctx.test)
      :ok = Snmp.register(target, {127, 0, 0, 1}, snmp(ctx))
      probe = %{@probe | oids: [@sys_uptime, @sys_descr, [1, 3, 6, 1, 2, 1, 1, 99, 0]]}
      before = System.os_time(:microsecond)

      assert %{
               ts: ts,
               addr: {127, 0, 0, 1},
               port: port,
               status: :ok,
               rtt_us: rtt,
               snmp: %{version: :v2c, op: :get, varbinds: varbinds}
             } = result = Snmp.measure(target, cred(@credential), probe)

      assert port == ctx.port
      assert map_size(result) == 6
      assert ts >= before and ts <= System.os_time(:microsecond)
      assert rtt > 0 and rtt < 1_000_000

      assert [
               {@sys_uptime, :TimeTicks, ticks},
               {@sys_descr, :"OCTET STRING", descr},
               {[1, 3, 6, 1, 2, 1, 1, 99, 0], :NULL, :noSuchObject}
             ] = varbinds

      assert is_integer(ticks)
      assert to_string(descr) == @descr
    end

    test "an errorStatus is an error with the RTT and without varbinds", ctx do
      target = name(ctx.test)
      :ok = Snmp.register(target, {127, 0, 0, 1}, snmp(ctx))
      probe = %{@probe | oids: List.duplicate(@sys_descr, 5)}

      assert %{status: :error, rtt_us: _, error: {:snmp, :tooBig, 0}, snmp: snmp} =
               Snmp.measure(target, cred(@credential), probe)

      assert snmp == %{version: :v2c, op: :get}
    end

    test "a wrong community is a timeout, as the agent does not answer", ctx do
      target = name(ctx.test)
      :ok = Snmp.register(target, {127, 0, 0, 1}, snmp(ctx, cred(@wrong)))
      started = System.monotonic_time(:millisecond)

      assert %{status: :timeout, timeout_ms: 200, snmp: %{version: :v2c, op: :get}} =
               result = Snmp.measure(target, cred(@credential), %{@probe | timeout_ms: 200})

      refute Map.has_key?(result, :rtt_us)
      assert (System.monotonic_time(:millisecond) - started) in 200..400
    end

    test "IPv6 goes to the IPv6 address", ctx do
      target = name(ctx.test)
      :ok = Snmp.register(target, {0, 0, 0, 0, 0, 0, 0, 1}, snmp(ctx))

      assert %{status: :ok, addr: {0, 0, 0, 0, 0, 0, 0, 1}} =
               Snmp.measure(target, cred(@credential), @probe)
    end

    test "raises for a target that is not registered", ctx do
      assert_raise RuntimeError, "cannot get the address of #{name(ctx.test)} (not_found)", fn ->
        Snmp.measure(name(ctx.test), cred(@credential), @probe)
      end
    end

    test "raises for a request too large for the manager to send", ctx do
      target = name(ctx.test)
      :ok = Snmp.register(target, {127, 0, 0, 1}, snmp(ctx))

      assert_raise RuntimeError, "sync_get2 failed (send_failed, tooBig)", fn ->
        Snmp.measure(target, cred(@credential), %{@probe | oids: List.duplicate(@sys_descr, 6000)})
      end
    end
  end

  describe "measure/3 with v3" do
    defp v3(ctx, credential, oids \\ [@sys_uptime]) do
      target = name(ctx.test, credential.name)
      :ok = Snmp.register(target, {127, 0, 0, 1}, snmp(ctx, credential))
      {target, Snmp.measure(target, credential, %{@probe | oids: oids})}
    end

    defp engine_id(target),
      do: elem(:snmpm.agent_info(String.to_charlist(target), :engine_id), 1)

    test "discovers the engine ID and gets, at each security level", ctx do
      log =
        capture_log(fn ->
          for credential <-
                Enum.map([@auth_priv, @auth_no_priv, @no_auth_no_priv, @md5_des], &cred/1) do
            started = System.monotonic_time(:millisecond)
            {target, result} = v3(ctx, credential)

            assert %{
                     status: :ok,
                     addr: {127, 0, 0, 1},
                     snmp: %{version: :v3, op: :get, varbinds: [{@sys_uptime, :TimeTicks, _}]}
                   } = result

            assert System.monotonic_time(:millisecond) - started < 500
            assert engine_id(target) == @agent_engine_id
          end
        end)

      for secret <- [@user, @auth_pass, @priv_pass], do: refute(log =~ secret)
    end

    test "syncs the time with the agent and sends again, within the attempt", ctx do
      {target, %{status: :ok}} = v3(ctx, cred(@auth_priv))
      {:ok, boots} = :snmpm_config.get_usm_eboots(@agent_engine_id)

      # As if the agent had restarted since: snmpm sends boots the agent
      # does not take, and gets a report of usmStatsNotInTimeWindows. That
      # is the start of a request with nothing to sync, which times out.
      # snmpm_config is internal to snmpm.
      :ok = :snmpm_config.set_usm_eboots(@agent_engine_id, boots - 1)
      started = System.monotonic_time(:millisecond)

      assert %{status: :ok, rtt_us: rtt} = Snmp.measure(target, cred(@auth_priv), @probe)
      assert System.monotonic_time(:millisecond) - started < 500
      assert rtt < 500_000
      assert :snmpm_config.get_usm_eboots(@agent_engine_id) == {:ok, boots}
    end

    test "a wrong key is an snmp_report, with the RTT", ctx do
      # A user of its own: snmpm holds one key per user and engine ID.
      credential =
        cred(@auth_priv, name: "wk", user: @user <> "-wk", auth_pass: "wr0ng-auth-pass")

      assert {_target,
              %{status: :error, rtt_us: _, error: {:snmp_report, @usm_stats_wrong_digests}} =
                result} = v3(ctx, credential)

      assert result.snmp == %{version: :v3, op: :get}
    end

    # Of snmpa: other agents, such as net-snmp, drop the request, which
    # times out. So does snmpa about once in 700 requests, when the garbage
    # happens to look like a scoped PDU, hence the tries
    # (docs/basic-design.md, 5).
    test "a wrong privacy key is an snmp_report, when the agent sends one", ctx do
      credential =
        cred(@auth_priv, name: "wp", user: @user <> "-wp", priv_pass: "wr0ng-priv-pass")

      result =
        Enum.reduce_while(1..5, nil, fn _, _ ->
          {_, result} = v3(ctx, credential)
          {if(result.status == :timeout, do: :cont, else: :halt), result}
        end)

      assert %{status: :error, error: {:snmp_report, @usm_stats_decryption_errors}} = result
    end

    test "an unknown user is an snmp_report, at every security level", ctx do
      for fields <- [@auth_priv, @no_auth_no_priv] do
        credential =
          cred(fields, user: "nobody-#{fields[:name]}", name: "#{fields[:name]}-nobody")

        assert {_, %{status: :error, error: {:snmp_report, @usm_stats_unknown_user_names}}} =
                 v3(ctx, credential)
      end
    end

    test "a new engine ID of the agent is discovered on the next attempt", ctx do
      {target, %{status: :ok}} = v3(ctx, cred(@auth_priv))
      # As if the agent had been replaced, keeping the address and the user.
      user = String.to_charlist(@user)
      key = :snmp.passwd2localized_key(:sha, String.to_charlist(@auth_pass), ~c"old-engine")

      config = [
        auth: :usmHMACSHAAuthProtocol,
        auth_key: key,
        priv: :usmAesCfb128Protocol,
        priv_key: Enum.take(key, 16)
      ]

      _ = :snmpm.unregister_usm_user(~c"old-engine", user)
      :ok = :snmpm.register_usm_user(~c"old-engine", user, config)
      agent = String.to_charlist(target)
      :ok = :snmpm.update_agent_info(:detchi, agent, :engine_id, ~c"old-engine")

      assert %{status: :error, error: {:snmp_report, @usm_stats_unknown_engine_ids}} =
               Snmp.measure(target, cred(@auth_priv), @probe)

      assert engine_id(target) == ~c""
      assert %{status: :ok} = Snmp.measure(target, cred(@auth_priv), @probe)
      assert engine_id(target) == @agent_engine_id
    end

    test "no answer to the discovery is a timeout, from its start", ctx do
      target = name(ctx.test)

      :ok =
        Snmp.register(target, {127, 0, 0, 1}, %{snmp(ctx, cred(@auth_priv)) | port: free_port()})

      before = System.os_time(:microsecond)

      assert %{status: :timeout, ts: ts, timeout_ms: 200, snmp: %{version: :v3, op: :get}} =
               result = Snmp.measure(target, cred(@auth_priv), %{@probe | timeout_ms: 200})

      refute Map.has_key?(result, :rtt_us)
      assert (ts - before) in 0..10_000
      assert (System.os_time(:microsecond) - before) in 200_000..400_000
      assert engine_id(target) == ~c""
    end

    test "targets on one agent share a user with the same credential", ctx do
      {_, %{status: :ok}} = v3(ctx, cred(@auth_priv))
      {_, %{status: :ok}} = v3(ctx, cred(@auth_priv, name: "same"))
    end

    test "a target on an agent and user taken with another credential raises", ctx do
      fields = Keyword.merge(@auth_priv, name: "cf1", user: @user <> "-cf")
      credential = cred(fields)
      {first, %{status: :error}} = v3(ctx, credential)
      second = name(ctx.test, "cf2")
      other = cred(fields, name: "cf2", auth_pass: "an0ther-auth-pass")
      :ok = Snmp.register(second, {127, 0, 0, 1}, snmp(ctx, other))

      message =
        "#{second} reaches the same SNMP engine with the same v3 user as #{first}, " <>
          "but with another credential; check the credentials of both"

      assert_raise RuntimeError, message, fn -> Snmp.measure(second, other, @probe) end

      # The first keeps its user; the agent does not know it here.
      assert %{error: {:snmp_report, @usm_stats_unknown_user_names}} =
               Snmp.measure(first, credential, @probe)
    end

    test "a registration again forgets the engine ID", ctx do
      {target, %{status: :ok}} = v3(ctx, cred(@auth_priv))
      :ok = Snmp.register(target, {127, 0, 0, 1}, snmp(ctx, cred(@auth_priv)))
      assert engine_id(target) == ~c""
      assert %{status: :ok} = Snmp.measure(target, cred(@auth_priv), @probe)
    end
  end

  describe "register/3" do
    test "registers again, at a new address or port", ctx do
      target = name(ctx.test)
      :ok = Snmp.register(target, {127, 0, 0, 1}, %{snmp(ctx) | port: free_port()})

      assert %{status: :timeout} =
               Snmp.measure(target, cred(@credential), %{@probe | timeout_ms: 100})

      :ok = Snmp.register(target, {127, 0, 0, 1}, snmp(ctx))
      assert %{status: :ok, port: port} = Snmp.measure(target, cred(@credential), @probe)
      assert port == ctx.port

      :ok = Snmp.register(target, {127, 0, 0, 1}, snmp(ctx))
      assert %{status: :ok} = Snmp.measure(target, cred(@credential), @probe)
    end
  end

  describe "the receive filter" do
    # A socket for an agent of the test's own, or for a sender.
    defp udp(ip) do
      family = if tuple_size(ip) == 4, do: :inet, else: :inet6
      {:ok, socket} = :gen_udp.open(0, [:binary, family, active: false, ip: ip])
      {:ok, port} = :inet.port(socket)
      {socket, port}
    end

    defp v2c(type, community, id) do
      uptime = varbind(oid: @sys_uptime, variabletype: :TimeTicks, value: 4242, org_index: 1)
      pdu = pdu(type: type, request_id: id, error_status: :noError, error_index: 0)
      pdu = pdu(pdu, varbinds: [uptime])
      :snmp_pdus.enc_message(message(version: :"version-2", vsn_hdr: community, data: pdu))
    end

    # Measures a target whose requests come to `agent`, and answers from
    # `sender`, with the request-id of the request. Returns the result
    # and the port of the manager.
    defp answer_from(target, agent, sender) do
      task =
        Task.async(fn -> Snmp.measure(target, cred(@credential), %{@probe | timeout_ms: 300}) end)

      {:ok, {_, manager_port, request}} = :gen_udp.recv(agent, 0, 1000)

      message(vsn_hdr: community, data: pdu(request_id: id)) =
        :snmp_pdus.dec_message(:binary.bin_to_list(request))

      {:ok, {addr, _}} = :inet.sockname(agent)
      :ok = :gen_udp.send(sender, addr, manager_port, v2c(:"get-response", community, id))
      {Task.await(task), manager_port}
    end

    defp drops do
      {:ok, drops} = :snmpm_config.get_stats_counter(:netIfMsgInDrops)
      drops
    end

    test "takes in a reply from the address and the port of the target only", ctx do
      target = name(ctx.test)
      {agent, port} = udp({127, 0, 0, 1})
      {stranger, _} = udp({127, 0, 0, 2})
      {other_port, _} = udp({127, 0, 0, 1})
      :ok = Snmp.register(target, {127, 0, 0, 1}, %{snmp(ctx) | port: port})
      before = drops()

      # The request-id is right, and so is the community.
      assert {%{status: :timeout}, _} = answer_from(target, agent, stranger)
      assert {%{status: :timeout}, _} = answer_from(target, agent, other_port)
      assert drops() - before == 2

      assert {%{status: :ok, snmp: %{varbinds: [{@sys_uptime, :TimeTicks, 4242}]}}, _} =
               answer_from(target, agent, agent)
    end

    test "drops what comes from another sender, with no log and no answer", ctx do
      target = name(ctx.test)
      {agent, port} = udp({127, 0, 0, 1})
      {stranger, _} = udp({127, 0, 0, 2})
      :ok = Snmp.register(target, {127, 0, 0, 1}, %{snmp(ctx) | port: port})
      {_, manager_port} = answer_from(target, agent, agent)

      datagrams =
        ["not SNMP"] ++
          for type <- [:"snmpv2-trap", :"inform-request", :"get-request", :"get-response"],
              do: v2c(type, ~c"public", 1)

      before = drops()

      log =
        capture_log(fn ->
          for datagram <- datagrams,
              do: :ok = :gen_udp.send(stranger, {127, 0, 0, 1}, manager_port, datagram)

          assert :gen_udp.recv(stranger, 0, 300) == {:error, :timeout}
        end)

      assert log == ""
      assert drops() - before == length(datagrams)
    end

    test "a registration again takes in the new address and port, not the old", ctx do
      target = name(ctx.test)
      {old, old_port} = udp({127, 0, 0, 1})
      {new, new_port} = udp({127, 0, 0, 1})
      :ok = Snmp.register(target, {127, 0, 0, 1}, %{snmp(ctx) | port: old_port})
      :ok = Snmp.register(target, {127, 0, 0, 1}, %{snmp(ctx) | port: new_port})

      assert {%{status: :timeout}, _} = answer_from(target, new, old)
      assert {%{status: :ok, port: ^new_port}, _} = answer_from(target, new, new)
    end

    test "targets on one address and port keep it apart", ctx do
      first = name(ctx.test, "first")
      second = name(ctx.test, "second")
      {agent, port} = udp({127, 0, 0, 1})
      {_, elsewhere} = udp({127, 0, 0, 1})
      :ok = Snmp.register(first, {127, 0, 0, 1}, %{snmp(ctx) | port: port})
      :ok = Snmp.register(second, {127, 0, 0, 1}, %{snmp(ctx) | port: port})
      :ok = Snmp.register(second, {127, 0, 0, 1}, %{snmp(ctx) | port: elsewhere})

      assert {%{status: :ok}, _} = answer_from(first, agent, agent)
    end

    test "IPv6 too", ctx do
      target = name(ctx.test)
      {agent, port} = udp({0, 0, 0, 0, 0, 0, 0, 1})
      {other_port, _} = udp({0, 0, 0, 0, 0, 0, 0, 1})
      :ok = Snmp.register(target, {0, 0, 0, 0, 0, 0, 0, 1}, %{snmp(ctx) | port: port})

      assert {%{status: :timeout}, _} = answer_from(target, agent, other_port)
      assert {%{status: :ok}, _} = answer_from(target, agent, agent)
    end

    test "takes nothing in without its table" do
      :ets.rename(Filter, Filter.Away)

      try do
        refute Filter.accept_recv(:transportDomainUdpIpv4, {{127, 0, 0, 1}, 161})
      after
        :ets.rename(Filter.Away, Filter)
      end
    end
  end

  describe "through a Target" do
    @describetag :tmp_dir

    setup %{test: test} do
      registry = :"#{test}.registry"
      start_supervised!({Detchi.Registry, name: registry})
      %{registry: registry, table: Addresses.create(:"#{test}.addresses")}
    end

    defp start_target(ctx, target) do
      start_supervised!(
        {Detchi.Target,
         target: target,
         data_dir: ctx.tmp_dir,
         resolve_interval_ms: 3_600_000,
         registry: ctx.registry,
         table: ctx.table,
         writer_opts: [housekeeper: self()]}
      )
    end

    defp lines(ctx, target) do
      :sys.get_state(Detchi.Registry.writer(ctx.registry, target))

      Path.wildcard(Path.join([ctx.tmp_dir, target, "*.jsonl"]))
      |> Enum.flat_map(&(&1 |> File.read!() |> String.split("\n", trim: true)))
      |> Enum.map(&:json.decode/1)
    end

    defp resolver(sup) do
      Enum.find_value(Supervisor.which_children(sup), fn
        {Detchi.Resolver, pid, _, _} -> pid
        _ -> nil
      end)
    end

    defp wait_until(fun, tries \\ 100) do
      cond do
        fun.() -> :ok
        tries == 0 -> flunk("timed out")
        true -> Process.sleep(20) && wait_until(fun, tries - 1)
      end
    end

    test "the Resolver registers the target, again when restarted, and the probe measures",
         ctx do
      name = name(ctx.test)

      target = %Target{
        name: name,
        host: "127.0.0.1",
        address: {127, 0, 0, 1},
        family: :auto,
        snmp: snmp(ctx),
        probes: [%{@probe | interval_ms: 100, timeout_ms: 50}]
      }

      log =
        capture_log(fn ->
          sup = start_target(ctx, target)
          wait_until(fn -> Enum.any?(lines(ctx, name), & &1["protocol"]) end)

          old = resolver(sup)
          ref = Process.monitor(old)
          Process.exit(old, :kill)
          assert_receive {:DOWN, ^ref, _, _, _}
          wait_until(fn -> resolver(sup) not in [nil, old] end)

          count = length(lines(ctx, name))
          wait_until(fn -> length(lines(ctx, name)) > count + 1 end)
        end)

      lines = lines(ctx, name)
      refute Enum.any?(lines, &(&1["status"] not in [nil, "ok"]))
      assert Enum.count(lines, &(&1["event"] == "start")) >= 2

      assert %{
               "probe" => "uptime",
               "protocol" => "snmp",
               "addr" => "127.0.0.1",
               "port" => port,
               "status" => "ok",
               "snmp" => %{
                 "version" => "v2c",
                 "op" => "get",
                 "varbinds" => [%{"oid" => "1.3.6.1.2.1.1.3.0", "type" => "TimeTicks"}]
               }
             } = Enum.find(lines, & &1["protocol"])

      assert port == ctx.port
      refute log =~ @community
    end

    test "a failure of snmpm is internal, with the port, and keeps the community out", ctx do
      name = name(ctx.test)

      # Not registered: the Resolver is told to leave it out.
      target = %Target{
        name: name,
        host: "127.0.0.1",
        address: {127, 0, 0, 1},
        family: :auto,
        snmp: snmp(ctx),
        probes: [%{@probe | interval_ms: 100, timeout_ms: 50}]
      }

      log =
        capture_log(fn ->
          start_supervised!(
            {Detchi.Target,
             target: target,
             data_dir: ctx.tmp_dir,
             resolve_interval_ms: 3_600_000,
             registry: ctx.registry,
             table: ctx.table,
             writer_opts: [housekeeper: self()],
             resolver_opts: [register: fn _ -> :ok end]}
          )

          wait_until(fn -> Enum.any?(lines(ctx, name), & &1["protocol"]) end)
        end)

      assert %{
               "status" => "error",
               "error" => %{"reason" => "internal"},
               "port" => port,
               "snmp" => %{"version" => "v2c", "op" => "get"}
             } = Enum.find(lines(ctx, name), & &1["protocol"])

      assert port == ctx.port
      assert log =~ "cannot get the address of #{name} (not_found)"
      refute log =~ @community
    end
  end

  test "Record encodes the result of measure/3", ctx do
    target = name(ctx.test)
    :ok = Snmp.register(target, {127, 0, 0, 1}, snmp(ctx))
    result = Snmp.measure(target, cred(@credential), %{@probe | oids: [@sys_uptime, @sys_descr]})

    line =
      %{target: target, probe: "uptime", protocol: :snmp}
      |> Map.merge(result)
      |> Detchi.Record.encode()
      |> IO.iodata_to_binary()

    assert line =~ ~s("addr":"127.0.0.1","port":#{ctx.port},"status":"ok")
    assert line =~ ~s({"oid":"1.3.6.1.2.1.1.1.0","type":"OctetString","value":"#{@descr}"})
  end
end
