defmodule Detchi.Config.Duration do
  @moduledoc """
  Durations in the config file: a positive integer with a unit, such as
  `500ms`, `60s`, `5m` or `1h` (docs/basic-design.md, 7.3).
  """

  @units %{"ms" => 1, "s" => 1_000, "m" => 60_000, "h" => 3_600_000}

  @doc "Parses a duration into milliseconds."
  @spec parse(String.t()) :: {:ok, pos_integer()} | :error
  def parse(text) when is_binary(text) do
    case Regex.run(~r/\A([1-9][0-9]*)(ms|s|m|h)\z/, text) do
      [_, number, unit] -> {:ok, String.to_integer(number) * Map.fetch!(@units, unit)}
      nil -> :error
    end
  end

  @doc "Formats milliseconds as a duration in the largest unit that divides them."
  @spec format(pos_integer()) :: String.t()
  def format(ms) when is_integer(ms) and ms > 0 do
    {unit, size} =
      @units
      |> Enum.sort_by(fn {_unit, size} -> -size end)
      |> Enum.find(fn {_unit, size} -> rem(ms, size) == 0 end)

    "#{div(ms, size)}#{unit}"
  end
end
