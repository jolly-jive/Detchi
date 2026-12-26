defmodule Detchi.Config.DurationTest do
  use ExUnit.Case, async: true

  alias Detchi.Config.Duration

  test "parses each unit into milliseconds" do
    assert Duration.parse("500ms") == {:ok, 500}
    assert Duration.parse("60s") == {:ok, 60_000}
    assert Duration.parse("5m") == {:ok, 300_000}
    assert Duration.parse("1h") == {:ok, 3_600_000}
  end

  test "rejects durations without a unit, zero, fractions and padding" do
    for text <- ["60", "0s", "05s", "1.5s", "-1s", " 1s", "1s ", "1 s", "1d", "1S", ""] do
      assert Duration.parse(text) == :error, text
    end
  end

  test "formats milliseconds in the largest unit that divides them" do
    assert Duration.format(500) == "500ms"
    assert Duration.format(1_500) == "1500ms"
    assert Duration.format(1_000) == "1s"
    assert Duration.format(90_000) == "90s"
    assert Duration.format(300_000) == "5m"
    assert Duration.format(7_200_000) == "2h"
  end
end
