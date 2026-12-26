defmodule Detchi.NetErrorTest do
  use ExUnit.Case, async: true

  alias Detchi.NetError

  describe "errno_result/2" do
    test "econnrefused is refused" do
      assert NetError.errno_result(:econnrefused, 1) ==
               %{ts: 1, status: :refused, error: {:errno, :econnrefused}}
    end

    test "no route, a host or a network down, and eperm are unreachable" do
      for errno <- [:ehostunreach, :enetunreach, :ehostdown, :enetdown, :eperm] do
        assert NetError.errno_result(errno, 1) ==
                 %{ts: 1, status: :unreachable, error: {:errno, errno}}
      end
    end

    test "an errno that is not about the network raises" do
      assert_raise RuntimeError, "unexpected error of a socket (ebadf)", fn ->
        NetError.errno_result(:ebadf, 1)
      end
    end
  end
end
