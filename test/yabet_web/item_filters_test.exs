defmodule YabetWeb.ItemFiltersTest do
  use ExUnit.Case, async: true

  alias YabetWeb.ItemFilters

  doctest YabetWeb.ItemFilters

  test "drops what a hand-typed URL can hold but a filter cannot" do
    assert ItemFilters.from_params(%{"q" => ["a"], "log" => %{"a" => "b"}, "members" => 1}, []) ==
             %{}

    assert ItemFilters.from_params(%{"q" => "\0"}, []) == %{}
    assert ItemFilters.from_params(%{"q" => "wh\0ip"}, []) == %{"q" => "whip"}
  end
end
