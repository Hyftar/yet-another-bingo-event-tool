defmodule Yabet.Osrs.ActivityTest do
  use ExUnit.Case, async: true

  alias Yabet.Osrs.Activity

  @today ~D[2026-12-30]

  defp days(readings, today \\ @today) do
    readings
    |> Enum.map(fn {at, value} -> %{"date" => at, "value" => value, "rank" => 1} end)
    |> Enum.reverse()
    |> Activity.days(today)
  end

  test "a gain counts for the day it was noticed" do
    assert days([
             {"2026-12-27T23:00:00.000Z", 100},
             {"2026-12-28T10:00:00.000Z", 100},
             {"2026-12-28T20:00:00.000Z", 150},
             {"2026-12-29T20:00:00.000Z", 150},
             {"2026-12-30T01:00:00.000Z", 151}
           ]) == %{
             active: [~D[2026-12-28], ~D[2026-12-30]],
             known: [~D[2026-12-28], ~D[2026-12-29], ~D[2026-12-30]]
           }
  end

  test "days nobody looked are only known when nothing was gained over them" do
    idle = days([{"2026-12-20T10:00:00.000Z", 100}, {"2026-12-24T10:00:00.000Z", 100}])
    assert idle == %{active: [], known: Enum.to_list(Date.range(~D[2026-12-21], ~D[2026-12-24]))}

    busy = days([{"2026-12-20T10:00:00.000Z", 100}, {"2026-12-24T10:00:00.000Z", 900}])
    assert busy == %{active: [~D[2026-12-24]], known: [~D[2026-12-24]]}
  end

  test "stays within the last 30 days" do
    readings = [{"2026-11-01T10:00:00.000Z", 1}, {"2026-12-30T10:00:00.000Z", 1}]
    assert %{active: [], known: known} = days(readings)
    assert {hd(known), List.last(known), length(known)} == {~D[2026-12-01], @today, 30}
  end

  test "says nothing without two readings, and skips what is not one" do
    nothing = %{active: [], known: []}
    assert days([]) == nothing
    assert days([{"2026-12-30T10:00:00.000Z", 5}]) == nothing
    assert days([{"2026-12-29T10:00:00.000Z", -1}, {"2026-12-30T10:00:00.000Z", 5}]) == nothing
    assert Activity.days([%{"value" => nil, "date" => nil}, "junk"], @today) == nothing
  end
end
