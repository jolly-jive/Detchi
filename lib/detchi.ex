defmodule Detchi do
  @moduledoc """
  What the modules of Detchi share: the version, and which exit reasons
  are a shutdown.
  """

  @version Mix.Project.config()[:version]

  @doc "The version of Detchi."
  @spec version() :: String.t()
  def version, do: @version

  @doc """
  Whether a process stops by a shutdown (`:normal`, `:shutdown` or
  `{:shutdown, term}`), not by a crash. Supervisors stop their children
  with `:shutdown`; SIGTERM comes this way.
  """
  @spec shutdown?(term()) :: boolean()
  def shutdown?(reason), do: reason in [:normal, :shutdown] or match?({:shutdown, _}, reason)
end
