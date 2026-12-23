# Tests tagged :escript build and run the escript; run them with
# `mix test --include escript`.
#
# Tests tagged :icmp open unprivileged ICMP sockets, which need
# net.ipv4.ping_group_range to include the groups of this user. Where the
# sockets cannot be opened, they are left out, with the reason. Not where
# CI is set (GitHub Actions sets it): there they must run, and fail.
# An :escript test must not need ICMP sockets: `--include escript` would
# take it back from this exclusion.
#
# Tests tagged :network need a default route, and a first router that
# sends Time Exceeded; leave them out with `mix test --exclude network`.
icmp =
  if System.get_env("CI") in [nil, ""] do
    Enum.find_value([:inet, :inet6], [], fn family ->
      case Detchi.Icmp.check(family) do
        :ok ->
          nil

        {:error, errno} ->
          IO.puts(:stderr, "Leaving out the :icmp tests: #{Detchi.Icmp.describe(family, errno)}")
          [:icmp]
      end
    end)
  else
    []
  end

ExUnit.start(exclude: [:escript | icmp])
