defmodule Yabet.Osrs.Sync do
  @moduledoc """
  Pulls accounts, names and snapshots from WOM into the local tables.

  Every HTTP call happens here, outside any database transaction. That split is
  deliberate: holding a transaction open across a request to a rate-limited
  third party is how you turn a slow API into a locked-up database.

  ## Why one request is enough

  `GET /players/:username` returns the account's fields *and* its
  `latestSnapshot` with all 113 metrics. So `sync_account/2` needs exactly one
  request to refresh both the account row and its stat history. That matters
  because WOM allows 20 requests per minute, or 100 with an API key.

  Name changes are a second endpoint, but they only need checking when
  `wom_last_changed_at` has moved -- see `Yabet.Workers.SyncNameChangesWorker`.
  """

  alias Yabet.Osrs.Account
  alias Yabet.Osrs.AccountName
  alias Yabet.Osrs.AccountSnapshot
  alias Yabet.Osrs.Activity
  alias Yabet.Osrs.NameHistory
  alias Yabet.WOM.Players

  require Ash.Query
  require Logger

  @type error :: {:error, :not_on_hiscores | term()}

  @doc """
  Finds an account on WOM by name and records it locally.

  This is the "each OSRS account must be found on WOM" rule. Two attempts, because
  WOM only knows about players someone has looked up before:

    1. `GET /players/:username`. Hits for anyone already tracked.
    2. On a 404, `POST /players/:username`, which makes WOM read the hiscores and
       create the player if they are on them. It returns the same `PlayerDetails`
       payload, so there is no third request.

  Still 404 after that and the name is not on the hiscores at all -- a typo, or an
  account that has never been ranked. `{:error, :not_on_hiscores}`, and nothing is
  written.

  On success the account is upserted on `wom_player_id`, its latest snapshot is
  recorded, and -- if it has none yet -- an opening name interval is seeded from
  the name WOM reports, so the account is immediately usable for a cross-check.
  The full rename history comes later, from `sync_name_history/2`.
  """
  @spec register_from_wom(String.t(), keyword()) :: {:ok, Ash.Resource.record()} | error()
  def register_from_wom(username, opts \\ []) when is_binary(username) do
    with {:ok, details} <- fetch_details(username) do
      record(details, opts)
    end
  end

  @doc """
  Refreshes an account we already hold from WOM, by its WOM player id.

  Uses the id rather than the name so a rename between syncs cannot make us look
  up the wrong account -- or, worse, a different account that has taken the name
  over.
  """
  @spec sync_account(Ash.Resource.record(), keyword()) ::
          {:ok, Ash.Resource.record()} | error()
  def sync_account(%{wom_player_id: wom_player_id}, opts \\ []) do
    case Players.details_by_id(wom_player_id) do
      {:ok, details} -> record(details, opts)
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Has WOM read the account off the hiscores again, and records what it finds.

  WOM only takes that request by name. If the name has changed hands, or is gone, the
  answer is not about this account: then it is read by its id instead, which is not
  fresher but is at least the right one.
  """
  @spec refresh_account(Ash.Resource.record(), keyword()) ::
          {:ok, Ash.Resource.record()} | error()
  def refresh_account(%{wom_player_id: wom_player_id} = account, opts \\ []) do
    case Players.update(account.username) do
      {:ok, %{"player" => %{"id" => ^wom_player_id}} = details} ->
        record(details, opts)

      {:ok, %{"id" => ^wom_player_id} = details} ->
        record(details, opts)

      {:ok, _somebody_else} ->
        sync_account(account, opts)

      {:error, {reason, _message}} when reason in [:not_found, :bad_request] ->
        sync_account(account, opts)

      # Flagged or archived: WOM will not update those, but still says what it has.
      {:error, {:unexpected_status, 403, _body}} ->
        sync_account(account, opts)

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc """
  Rebuilds an account's name history from `GET /players/:username/names`.

  Rebuilds rather than appends: WOM can revise the list (a pending change gets
  approved, or a stale one is denied), and deriving the whole thing from the
  current answer is the only way to stay consistent with it. Rows an admin marked
  `:manual` are left alone, since they exist precisely because WOM was wrong.
  """
  @spec sync_name_history(Ash.Resource.record(), keyword()) ::
          {:ok, [Ash.Resource.record()]} | error()
  def sync_name_history(account, opts \\ []) do
    case Players.name_changes(account.username) do
      {:ok, name_changes} when is_list(name_changes) ->
        {:ok, replace_name_history(account, name_changes, opts)}

      {:ok, unexpected} ->
        {:error, {:unexpected_body, unexpected}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc """
  Looks up on which of the last days the account was played.

  By name, as WOM offers nothing else, so the account should have been refreshed just
  before. See `Yabet.Workers.SyncActivityWorker`.
  """
  @spec sync_activity(Ash.Resource.record(), keyword()) :: {:ok, Ash.Resource.record()} | error()
  def sync_activity(account, opts \\ []) do
    now = DateTime.utc_now()
    today = DateTime.to_date(now)
    # A day early, for something to compare the first day with.
    from = today |> Activity.first_day() |> Date.add(-1) |> DateTime.new!(~T[00:00:00])

    case Players.snapshots_timeline(account.username, :overall, start_date: from, end_date: now) do
      {:ok, timeline} when is_list(timeline) ->
        days = Activity.days(timeline, today)

        account
        |> Ash.Changeset.for_update(
          :record_activity,
          %{active_days: days.active, known_days: days.known},
          opts
        )
        |> Ash.update()

      {:ok, unexpected} ->
        {:error, {:unexpected_body, unexpected}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  # WOM creates the player on a forced update if they exist on the hiscores, so a
  # 404 on the read is not yet a "no such account".
  defp fetch_details(username) do
    case Players.details(username) do
      {:ok, details} ->
        {:ok, details}

      {:error, {:not_found, _message}} ->
        case Players.update(username) do
          {:ok, details} -> {:ok, details}
          {:error, {:not_found, _message}} -> {:error, :not_on_hiscores}
          {:error, {:bad_request, _message}} -> {:error, :not_on_hiscores}
          {:error, reason} -> {:error, reason}
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  # `POST /players/:username` answers with the player wrapped, the read does not.
  defp record(%{"player" => player} = _wrapped, opts), do: record(player, opts)

  defp record(details, opts) when is_map(details) do
    with {:ok, account} <- upsert_account(details, opts) do
      seed_name_history(account, opts)
      account = maybe_record_snapshot(account, details["latestSnapshot"], opts)
      {:ok, account}
    end
  end

  # An account with no name intervals cannot be cross-checked at all, so one is
  # opened from the name WOM currently reports. That costs no extra request, and
  # it is deliberately not the full history: fetching `/names` would double the
  # cost of every registration to fill in renames that mostly do not exist.
  #
  # The real history arrives on the next name sync. `names_synced_at` is left nil
  # here, which is exactly what `Yabet.Workers.SyncNameChangesWorker` looks for.
  defp seed_name_history(account, opts) do
    if Ash.exists?(Ash.Query.filter(AccountName, osrs_account_id == ^account.id), opts) do
      :ok
    else
      [interval] = NameHistory.build(account, [])

      AccountName
      |> Ash.Changeset.for_create(
        :create,
        Map.put(interval, :osrs_account_id, account.id),
        opts
      )
      |> Ash.create!()

      :ok
    end
  end

  defp upsert_account(details, opts) do
    Account
    |> Ash.Changeset.for_create(:upsert_from_wom, account_attrs(details), opts)
    |> Ash.create()
  end

  defp account_attrs(details) do
    %{
      wom_player_id: details["id"],
      username: details["username"] || details["displayName"],
      display_name: details["displayName"] || details["username"],
      account_type: enum(details["type"], :unknown),
      build: enum(details["build"], :main),
      wom_status: enum(details["status"], :active),
      country: details["country"],
      combat_level: details["combatLevel"],
      wom_registered_at: iso8601(details["registeredAt"]),
      wom_updated_at: iso8601(details["updatedAt"]),
      wom_last_changed_at: iso8601(details["lastChangedAt"])
    }
  end

  defp maybe_record_snapshot(account, nil, _opts), do: account

  defp maybe_record_snapshot(account, snapshot, opts) do
    case record_snapshot(account, snapshot, opts) do
      {:ok, _snapshot} ->
        account

      # A snapshot we cannot store is not worth failing the whole sync over: the
      # account row itself is still fresher than it was.
      {:error, reason} ->
        Logger.warning(
          "Osrs.Sync: kept account #{account.wom_player_id} but dropped its snapshot: " <>
            inspect(reason)
        )

        account
    end
  end

  @doc """
  Stores one WOM snapshot and closes the interval of the one it supersedes.

  Idempotent on `wom_snapshot_id`: WOM only takes a new snapshot when something
  changed, so a sync that runs more often than the player plays sees the same id
  repeatedly, and re-recording it would be both wasteful and a constraint
  violation.
  """
  @spec record_snapshot(Ash.Resource.record(), map(), keyword()) ::
          {:ok, Ash.Resource.record()} | {:error, term()}
  def record_snapshot(account, snapshot, opts \\ []) do
    with {:ok, captured_at} <- require_timestamp(snapshot["createdAt"]) do
      wom_snapshot_id = wom_snapshot_id(snapshot["id"])

      if already_recorded?(account.id, wom_snapshot_id, captured_at, opts) do
        {:ok, :already_recorded}
      else
        insert_snapshot(account, snapshot, wom_snapshot_id, captured_at, opts)
      end
    end
  end

  # WOM sends `-1` as the snapshot id when the payload is a live hiscores read it
  # has not persisted, rather than a row from its snapshot table. That is a
  # sentinel, not an identifier: treating it as one made the first account to
  # arrive claim `-1` globally and every later account look already-recorded.
  defp wom_snapshot_id(id) when is_integer(id) and id > 0, do: id
  defp wom_snapshot_id(_sentinel_or_missing), do: nil

  defp insert_snapshot(account, snapshot, wom_snapshot_id, captured_at, opts) do
    data = snapshot["data"] || %{}

    attrs = %{
      osrs_account_id: account.id,
      wom_snapshot_id: wom_snapshot_id,
      captured_at: captured_at,
      imported_at: iso8601(snapshot["importedAt"]),
      data: data,
      overall_experience: skill_value(data, "overall", "experience"),
      total_level: skill_value(data, "overall", "level"),
      ehp: computed_value(data, "ehp"),
      ehb: computed_value(data, "ehb")
    }

    # Closing the open interval and opening the new one has to be atomic, or the
    # exclusion constraint sees two rows claiming "now" and rejects the insert.
    Ash.transaction(
      [AccountSnapshot],
      fn ->
        close_open_snapshot(account.id, captured_at, opts)

        AccountSnapshot
        |> Ash.Changeset.for_create(:create, attrs, opts)
        |> Ash.create!()
      end,
      opts
    )
  end

  defp close_open_snapshot(account_id, boundary, opts) do
    AccountSnapshot
    |> Ash.Query.filter(osrs_account_id == ^account_id and is_nil(valid_to))
    |> Ash.read!(opts)
    |> Enum.each(fn open ->
      # A snapshot captured at or before the open one is out of order, which WOM
      # can do when it backfills history. Leave the newer row open and let the
      # older one land closed instead.
      if DateTime.compare(boundary, open.valid_from) == :gt do
        open
        |> Ash.Changeset.for_update(:close_interval, %{valid_to: boundary}, opts)
        |> Ash.update!()
      end
    end)
  end

  # A real WOM snapshot id is globally unique, so it alone settles the question.
  # Without one, the account and capture time do: WOM will not read the hiscores
  # twice at the same instant for the same player.
  defp already_recorded?(account_id, wom_snapshot_id, captured_at, opts) do
    query =
      if is_integer(wom_snapshot_id) do
        Ash.Query.filter(AccountSnapshot, wom_snapshot_id == ^wom_snapshot_id)
      else
        Ash.Query.filter(
          AccountSnapshot,
          osrs_account_id == ^account_id and valid_from == ^captured_at
        )
      end

    Ash.exists?(query, opts)
  end

  # Rebuilt wholesale, so an interval WOM has revised does not linger next to the
  # corrected one and trip the no-overlap constraint.
  defp replace_name_history(account, name_changes, opts) do
    intervals = NameHistory.build(account, name_changes)

    Ash.transaction(
      [AccountName],
      fn ->
        # Two rebuilds at once would each delete the rows of the other.
        Account
        |> Ash.Query.filter(id == ^account.id)
        |> Ash.Query.lock(:for_update)
        |> Ash.read_one!(opts)

        AccountName
        |> Ash.Query.filter(osrs_account_id == ^account.id and source != :manual)
        |> Ash.read!(opts)
        |> Enum.each(&Ash.destroy!(&1, opts))

        names =
          Enum.map(intervals, fn interval ->
            AccountName
            |> Ash.Changeset.for_create(
              :create,
              Map.put(interval, :osrs_account_id, account.id),
              opts
            )
            |> Ash.create!()
          end)

        # Inside the transaction, so a failure part-way through does not leave the
        # account looking freshly synced with a half-written history.
        account
        |> Ash.Changeset.for_update(:mark_names_synced, %{}, opts)
        |> Ash.update!()

        names
      end,
      opts
    )
    |> case do
      {:ok, names} -> names
      {:error, reason} -> raise "could not rebuild name history: #{inspect(reason)}"
    end
  end

  defp skill_value(data, metric, key) do
    normalize_unranked(get_in(data, ["skills", metric, key]))
  end

  defp computed_value(data, metric) do
    case normalize_unranked(get_in(data, ["computed", metric, "value"])) do
      nil -> nil
      value -> Decimal.from_float(value / 1)
    end
  end

  # WOM uses -1 for "not on the hiscores for this metric". Zero would be a lie
  # and -1 leaks an API convention, so the extracted columns carry nil instead.
  defp normalize_unranked(value) when is_number(value) and value >= 0, do: value
  defp normalize_unranked(_unranked_or_missing), do: nil

  defp require_timestamp(value) do
    case iso8601(value) do
      nil -> {:error, {:missing_timestamp, value}}
      timestamp -> {:ok, timestamp}
    end
  end

  defp iso8601(nil), do: nil

  defp iso8601(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, datetime, _offset} -> datetime
      {:error, _reason} -> nil
    end
  end

  defp iso8601(%DateTime{} = value), do: value
  defp iso8601(_other), do: nil

  defp enum(nil, default), do: default

  defp enum(value, default) when is_binary(value) do
    # WOM sends snake_case strings that line up with the resource's `one_of`
    # values, but a type it adds later must not crash a sync.
    String.to_existing_atom(value)
  rescue
    ArgumentError -> default
  end

  defp enum(_other, default), do: default
end
