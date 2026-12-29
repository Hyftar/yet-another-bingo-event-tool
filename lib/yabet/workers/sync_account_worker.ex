defmodule Yabet.Workers.SyncAccountWorker do
  @moduledoc """
  Refreshes one OSRS account, and its stats, from WOM.

  One request does both: `GET /players/:id` returns the account's fields *and*
  its `latestSnapshot` with all 113 metrics. That is why the whole sync costs one
  request per account rather than two, which matters against WOM's 20 requests
  per minute (100 with an API key).

  Enqueued per account by `Yabet.Workers.SyncAccountsDispatchWorker`. Nothing
  scored depends on this running on time -- the board is still scored from WOM
  competition gains -- so a delayed or dropped job only widens the gap between
  snapshots an admin has to judge a screenshot by.
  """

  use Oban.Worker, queue: :default, max_attempts: 3

  alias Yabet.Osrs

  require Logger

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"osrs_account_id" => account_id}}) do
    case Ash.get(Osrs.Account, account_id) do
      {:ok, account} -> sync(account)
      # The account was deleted between the fan-out and this job. Retrying will
      # never find it.
      {:error, _reason} -> {:cancel, {:account_not_found, account_id}}
    end
  end

  def perform(%Oban.Job{}) do
    {:cancel, {:missing_arg, "osrs_account_id"}}
  end

  defp sync(account) do
    case Osrs.sync_account(account) do
      {:ok, _account} ->
        Yabet.Bingo.RosterNotifier.broadcast_account(account.id)

      # WOM does not know this player id any more, or rejects the request outright.
      # Neither improves on retry.
      {:error, {reason, _message}} when reason in [:not_found, :bad_request] ->
        Logger.warning(
          "SyncAccountWorker: WOM rejected player #{account.wom_player_id} (#{reason})"
        )

        {:cancel, {reason, account.wom_player_id}}

      # Rate limits, WOM outages and transport blips are worth another attempt.
      {:error, reason} ->
        {:error, reason}
    end
  end
end
