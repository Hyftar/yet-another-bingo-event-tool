defmodule Yabet.Workers.SyncNameChangesWorker do
  @moduledoc """
  Rebuilds the name history of accounts whose names may have moved.

  Renames are rare, and checking every account every time would spend most of
  WOM's rate limit confirming that nothing happened. So this only looks at
  accounts whose `wom_last_changed_at` is newer than the last time we read their
  names -- WOM bumps that field whenever it notices any change to the account, so
  it cannot have renamed without it moving.

  That makes this job cheap enough to run daily, and it depends on
  `Yabet.Workers.SyncAccountWorker` having run first to bring
  `wom_last_changed_at` up to date.

  Called with `%{"osrs_account_id" => id}` for one account, or no args to sweep
  every account that looks stale.
  """

  use Oban.Worker, queue: :default, max_attempts: 3

  alias Yabet.Osrs
  alias Yabet.Osrs.Account

  require Ash.Query
  require Logger

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"osrs_account_id" => account_id}}) do
    case Ash.get(Account, account_id) do
      {:ok, account} -> sync(account)
      {:error, _reason} -> {:cancel, {:account_not_found, account_id}}
    end
  end

  def perform(%Oban.Job{}) do
    stale = stale_accounts()

    Logger.info("SyncNameChangesWorker: #{length(stale)} account(s) may have renamed")

    stale
    |> Enum.map(&new(%{osrs_account_id: &1.id}))
    |> Oban.insert_all()

    :ok
  end

  defp sync(account) do
    case Osrs.sync_name_history(account) do
      {:ok, _names} ->
        :ok

      {:error, {reason, _message}} when reason in [:not_found, :bad_request] ->
        Logger.warning(
          "SyncNameChangesWorker: WOM rejected names for #{account.username} (#{reason})"
        )

        {:cancel, {reason, account.username}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  # Never had its names read, or WOM has seen the account change since we last
  # read them. Compared against `names_synced_at` rather than `last_synced_at`;
  # see the attribute's docs on `Yabet.Osrs.Account` for why that distinction
  # matters.
  defp stale_accounts do
    Account
    |> Ash.Query.filter(
      is_nil(names_synced_at) or
        (not is_nil(wom_last_changed_at) and wom_last_changed_at > names_synced_at)
    )
    |> Ash.Query.select([:id])
    |> Ash.read!()
  end
end
