defmodule Yabet.Bingo.PlayerActivity do
  @moduledoc """
  On how many of the last days a participant played, over all their accounts.

  A day counts once, whichever account it was on. It counts as one they did not play when
  that is known of every account, and as unknown otherwise.

  With too few known days there is no telling, and the answer is `nil`. That is not the
  same as zero: somebody Wise Old Man never looks at may well play every day.

  A lookup is only good for a week. Past that it says how much they used to play.
  """

  alias Yabet.Osrs.Activity

  @enough_days 20
  @good_for_days 7

  @doc "The number of days, out of `Yabet.Osrs.Activity.window/0`."
  @spec active_days([Yabet.Osrs.Account.t()]) :: non_neg_integer() | nil
  def active_days([]), do: nil

  def active_days(accounts) do
    accounts = Enum.map(accounts, &forget_old/1)
    active = accounts |> Enum.map(&set(&1.active_days)) |> Enum.reduce(&MapSet.union/2)
    idle = accounts |> Enum.map(&idle/1) |> Enum.reduce(&MapSet.intersection/2)
    known = MapSet.union(active, idle)

    # Accounts can have been looked up on different days.
    last = Enum.max(known, Date, fn -> nil end)
    recent? = fn day -> not Date.before?(day, Activity.first_day(last)) end

    if Enum.count(known, recent?) >= @enough_days, do: Enum.count(active, recent?)
  end

  defp forget_old(%{activity_synced_at: nil} = account), do: account

  defp forget_old(%{activity_synced_at: synced_at} = account) do
    if DateTime.diff(DateTime.utc_now(), synced_at, :day) >= @good_for_days,
      do: %{account | active_days: nil, known_days: nil},
      else: account
  end

  defp idle(account), do: MapSet.difference(set(account.known_days), set(account.active_days))

  defp set(days), do: MapSet.new(days || [])
end
