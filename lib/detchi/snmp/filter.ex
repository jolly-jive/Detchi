defmodule Detchi.Snmp.Filter do
  @moduledoc """
  The network interface filter of `snmpm` (docs/basic-design.md, 5):
  only datagrams from the address and port of a registered target are
  taken in.

  The manager listens on every address, and its socket is not connected
  to any agent, so it gets datagrams from anyone. Without this filter,
  those from unknown senders go to the default user of `snmpm`, which
  logs each of them; informs are answered; and a v2c reply is matched by
  its request-id alone, from whatever address and port.

  `accept_recv/2` is called by `snmpm_net_if` for each datagram, before
  it is decoded, and a `false` has it dropped with no log and no answer.
  It only looks the sender up in a table, as it runs in the process that
  receives every datagram. `snmpm_net_if` takes an exception from it as a
  pass, so it turns one into `false` itself: without the table, nothing
  is taken in.

  The table holds `{{domain, {addr, port}}, target}`, written by
  `Detchi.Snmp.register/3`. Two targets may share an address and a
  port, so a row is kept per target.
  """

  @behaviour :snmpm_network_interface_filter

  @table __MODULE__

  @doc "Creates the table, owned by the caller."
  @spec create() :: :ok
  def create do
    :ets.new(@table, [:bag, :public, :named_table, read_concurrency: true])
    :ok
  end

  @doc """
  Takes in datagrams from `domain` and `{addr, port}` for `target`, and
  no longer from where it was before. The new sender is added before
  the old one is removed, so a target registered again at the same
  address is never shut out.
  """
  @spec allow(term(), atom(), {:inet.ip_address(), :inet.port_number()}) :: :ok
  def allow(target, domain, addr) do
    sender = {domain, addr}
    :ets.insert(@table, {sender, target})
    :ets.select_delete(@table, [{{:"$1", target}, [{:"=/=", :"$1", {:const, sender}}], [true]}])
    :ok
  end

  @impl true
  def accept_recv(domain, addr) do
    :ets.member(@table, {domain, addr})
  rescue
    _ -> false
  end

  @impl true
  def accept_send(_domain, _addr), do: true

  @impl true
  def accept_recv_pdu(_domain, _addr, _type), do: true

  @impl true
  def accept_send_pdu(_domain, _addr, _type), do: true
end
