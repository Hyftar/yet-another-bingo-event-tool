defmodule Yabet.Bingo.PlayerActivityTest do
  use ExUnit.Case, async: true

  alias Yabet.Bingo.PlayerActivity

  # Days are given as how long before the last one they were.
  defp account(active, known, looked_up \\ 0) do
    %{
      active_days: Enum.map(active, &day/1),
      known_days: Enum.map(known, &day/1),
      activity_synced_at: DateTime.add(DateTime.utc_now(), -looked_up, :day)
    }
  end

  defp day(ago), do: Date.add(~D[2026-12-30], -ago)
  defp untracked, do: %{active_days: nil, known_days: nil, activity_synced_at: nil}

  test "needs 20 known days, and tells idle from unknown" do
    assert PlayerActivity.active_days([account(0..4, 0..19)]) == 5
    assert PlayerActivity.active_days([account([], 0..29)]) == 0
    assert PlayerActivity.active_days([account(0..4, 0..18)]) == nil
    assert PlayerActivity.active_days([untracked()]) == nil
    assert PlayerActivity.active_days([]) == nil
  end

  test "a day counts once, whichever account it was on" do
    assert PlayerActivity.active_days([account(0..9, 0..29), account(5..14, 0..29)]) == 15
  end

  test "an account nobody looks at leaves the idle days of the other in doubt" do
    assert PlayerActivity.active_days([account(0..24, 0..29), untracked()]) == 25
    assert PlayerActivity.active_days([account(0..4, 0..29), untracked()]) == nil
  end

  test "accounts looked up on different days are still held to 30 days" do
    assert PlayerActivity.active_days([account(0..29, 0..29), account(5..34, 5..34)]) == 30
  end

  test "a lookup is good for a week" do
    assert PlayerActivity.active_days([account(0..9, 0..29, 6)]) == 10
    assert PlayerActivity.active_days([account(0..9, 0..29, 7)]) == nil
    assert PlayerActivity.active_days([account(0..24, 0..29), account(0..29, 0..29, 40)]) == 25
  end
end
