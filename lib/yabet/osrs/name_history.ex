defmodule Yabet.Osrs.NameHistory do
  @moduledoc """
  Turns WOM's name-change records into the validity intervals
  `Yabet.Osrs.AccountName` stores.

  WOM reports changes, not intervals. `GET /players/:username/names` gives rows
  like this, newest first:

      %{"id" => 294279, "oldName" => "Lynx Titan", "newName" => "Lynx titan",
        "status" => "approved", "resolvedAt" => "2023-10-27T17:19:22.495Z", ...}

  Each change is a boundary between two intervals, so a list of N changes
  describes N + 1 names: the one the account started with, then one per change.
  `build/2` does that conversion.

  ## What gets thrown away

  Only `approved` changes with a `resolvedAt` count. WOM also returns `pending`
  and `denied` ones, and treating either as real would invent a rename that never
  happened.

  ## Where the timestamps come from, and why they are approximate

  `resolvedAt` is when WOM *resolved* the change, not when the player renamed in
  game. WOM finds out by noticing the old name went off the hiscores and a new
  one appeared, which can lag by hours or days. So an interval boundary is a
  best estimate, and a submission made near a rename can fall on the wrong side
  of it. `Yabet.Osrs.resolve_name/3` is the part that copes with that, by
  treating a near miss as a soft match for an admin to eyeball rather than a
  mismatch.

  The first interval opens at the account's `wom_registered_at`, since that is
  the earliest moment WOM can speak to. Failing that it falls back to the change
  record's own `createdAt`, and failing that to the OSRS launch date -- a floor
  that is certainly early enough and keeps `valid_from` non-null.
  """

  alias Yabet.Osrs.Username

  # Old School RuneScape's release. Nothing can predate it, so it is a safe floor
  # for an account whose registration date WOM does not know.
  @osrs_launch ~U[2013-02-22 00:00:00.000000Z]

  @type interval :: %{
          username: String.t(),
          display_name: String.t(),
          valid_from: DateTime.t(),
          valid_to: DateTime.t() | nil,
          source: :wom_registration | :wom_name_change | :wom_current,
          wom_name_change_id: integer() | nil
        }

  @type account :: %{
          optional(any()) => any(),
          display_name: String.t(),
          wom_registered_at: DateTime.t() | nil,
          wom_last_changed_at: DateTime.t() | nil
        }

  @doc """
  Builds the full interval list for `account` from WOM's `name_changes`.

  Returns them oldest first. Exactly one interval has `valid_to: nil` and it is
  the last, holding the account's current name. Adjacent intervals meet exactly:
  one's `valid_to` is the next one's `valid_from`, so the half-open ranges tile
  the timeline with no gap and no overlap -- which is what the exclusion
  constraint on the table requires.

  ## Examples

  An account that has never renamed gets a single open interval:

      iex> account = %{display_name: "Zezima", wom_registered_at: ~U[2020-04-22 18:54:52.487000Z], wom_last_changed_at: nil}
      iex> [interval] = Yabet.Osrs.NameHistory.build(account, [])
      iex> {interval.display_name, interval.valid_to, interval.source}
      {"Zezima", nil, :wom_current}

  """
  @spec build(account(), [map()]) :: [interval()]
  def build(account, name_changes) when is_list(name_changes) do
    name_changes
    |> Enum.flat_map(&parse/1)
    |> Enum.sort_by(& &1.resolved_at, DateTime)
    |> intervals(account)
    |> ensure_current(account)
  end

  # Only approved changes describe something that actually happened. A change
  # missing `resolvedAt` cannot be placed on the timeline at all.
  defp parse(%{"status" => "approved"} = change) do
    with {:ok, resolved_at} <- timestamp(change["resolvedAt"]),
         old_name when is_binary(old_name) <- change["oldName"],
         new_name when is_binary(new_name) <- change["newName"] do
      [
        %{
          id: change_id(change["id"]),
          old_name: old_name,
          new_name: new_name,
          resolved_at: resolved_at,
          created_at: change["createdAt"] |> timestamp() |> ok_or_nil()
        }
      ]
    else
      _unusable -> []
    end
  end

  defp parse(_not_approved), do: []

  # WOM uses non-positive ids as sentinels for records it has not persisted.
  # Storing one would make it look like a real idempotency key and collide with
  # the next account's sentinel.
  defp change_id(id) when is_integer(id) and id > 0, do: id
  defp change_id(_sentinel_or_missing), do: nil

  # No changes on record: whatever the account is called now, it has been called
  # for as long as WOM has known it.
  defp intervals([], account) do
    [
      %{
        username: Username.normalize(account.display_name),
        display_name: account.display_name,
        valid_from: opens_at(account, nil),
        valid_to: nil,
        source: :wom_current,
        wom_name_change_id: nil
      }
    ]
  end

  defp intervals([first | _] = changes, account) do
    # The name the account held before the earliest change we know about. It is
    # closed by that change rather than opened by one, so it carries no change id
    # -- `wom_name_change_id` identifies the interval a change *created*.
    initial = %{
      username: Username.normalize(first.old_name),
      display_name: first.old_name,
      valid_from: opens_at(account, first),
      valid_to: first.resolved_at,
      source: :wom_registration,
      wom_name_change_id: nil
    }

    opened =
      changes
      |> Enum.zip(Enum.drop(changes, 1) ++ [nil])
      |> Enum.map(fn {change, next} ->
        %{
          username: Username.normalize(change.new_name),
          display_name: change.new_name,
          valid_from: change.resolved_at,
          valid_to: next && next.resolved_at,
          source: :wom_name_change,
          wom_name_change_id: change.id
        }
      end)

    [initial | opened]
  end

  # WOM's change list can be missing the account's newest rename, so the last
  # interval sometimes disagrees with the name the account currently has. Rather
  # than trust the stale list, close it off and add what we can see is true now.
  defp ensure_current(intervals, account) do
    last = List.last(intervals)

    if Username.normalize(last.display_name) == Username.normalize(account.display_name) do
      intervals
    else
      boundary = boundary_after(last.valid_from, account.wom_last_changed_at)

      List.replace_at(intervals, -1, %{last | valid_to: boundary}) ++
        [
          %{
            username: Username.normalize(account.display_name),
            display_name: account.display_name,
            valid_from: boundary,
            valid_to: nil,
            source: :wom_current,
            wom_name_change_id: nil
          }
        ]
    end
  end

  # The interval being closed has to keep a non-empty range, so the boundary can
  # never land at or before where it opened.
  defp boundary_after(valid_from, candidate) do
    floor = DateTime.add(valid_from, 1, :microsecond)

    case candidate do
      %DateTime{} = candidate ->
        if DateTime.compare(candidate, floor) == :gt, do: candidate, else: floor

      nil ->
        max_datetime(floor, DateTime.utc_now())
    end
  end

  defp max_datetime(a, b), do: if(DateTime.compare(a, b) == :gt, do: a, else: b)

  defp opens_at(account, change) do
    account
    |> Map.get(:wom_registered_at)
    |> case do
      %DateTime{} = registered_at -> registered_at
      nil -> (change && change.created_at) || @osrs_launch
    end
  end

  defp timestamp(nil), do: :error

  defp timestamp(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, datetime, _offset} -> {:ok, datetime}
      {:error, _reason} -> :error
    end
  end

  defp timestamp(%DateTime{} = value), do: {:ok, value}
  defp timestamp(_other), do: :error

  defp ok_or_nil({:ok, value}), do: value
  defp ok_or_nil(:error), do: nil
end
