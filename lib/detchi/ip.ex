defmodule Detchi.IP do
  @moduledoc """
  The address family of an IP address, and the socket option of the TTL
  (hop limit) of each family, shared by the probes.
  """

  @doc "The address family of an IP address."
  @spec family(:inet.ip_address()) :: :inet | :inet6
  def family({_, _, _, _}), do: :inet
  def family({_, _, _, _, _, _, _, _}), do: :inet6

  @doc "The `:socket` option of the TTL (`:inet`) or the hop limit (`:inet6`)."
  @spec ttl_option(:inet | :inet6) :: {:ip, :ttl} | {:ipv6, :unicast_hops}
  def ttl_option(:inet), do: {:ip, :ttl}
  def ttl_option(:inet6), do: {:ipv6, :unicast_hops}
end
