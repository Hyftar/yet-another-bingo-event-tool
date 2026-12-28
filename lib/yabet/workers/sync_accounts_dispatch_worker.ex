defmodule Yabet.Workers.SyncAccountsDispatchWorker do
  @moduledoc """
  Enqueues one `Yabet.Workers.SyncAccountWorker` job per account in a running event.

  Splits the work the same way `Yabet.Workers.DaySummaryDispatchWorker` does, and
  for the same reason: an account whose WOM lookup fails is retried on its own
  rather than dragging down every account that already succeeded.

  ## Spacing the jobs out

  WOM allows 20 requests per minute without an API key and 100 with one. Firing
  every job at once would blow through that and earn a wall of 429s, so each job
  is scheduled a fixed interval after the last. Sixty accounts at three seconds
  apart is three minutes of trickle, which is nothing against a poll that runs
  every half hour.

  This deliberately does not use Oban's rate limiting, which is a Pro feature.
  """

  use Oban.Worker, queue: :default, max_attempts: 3

  alias Yabet.Bingo
  alias Yabet.Workers.SyncAccountWorker

  require Ash.Query
  require Logger

  # Three seconds apart is 20 requests a minute, which is the un-keyed WOM limit.
  # Safe even if `WOM_API_KEY` goes missing.
  @seconds_between_jobs 3

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    account_ids = accounts_in_running_events()

    if account_ids == [] do
      Logger.info("SyncAccountsDispatchWorker: no running event has registered accounts")
      :ok
    else
      enqueue(account_ids)
    end
  end

  defp enqueue(account_ids) do
    account_ids
    |> Enum.with_index()
    |> Enum.map(fn {account_id, index} ->
      SyncAccountWorker.new(%{osrs_account_id: account_id},
        schedule_in: index * @seconds_between_jobs
      )
    end)
    |> Oban.insert_all()

    Logger.info(
      "SyncAccountsDispatchWorker: queued #{length(account_ids)} account sync(s), " <>
        "spread over #{length(account_ids) * @seconds_between_jobs}s"
    )

    :ok
  end

  # Accounts registered in an event being played, de-duplicated: the same account can
  # play in two concurrent events and only needs pulling once.
  defp accounts_in_running_events do
    case Bingo.list_running_events() do
      {:ok, []} ->
        []

      {:ok, events} ->
        event_ids = Enum.map(events, & &1.id)

        Bingo.ParticipantAccount
        |> Ash.Query.filter(event_id in ^event_ids)
        |> Ash.Query.select([:osrs_account_id])
        |> Ash.read!()
        |> Enum.map(& &1.osrs_account_id)
        |> Enum.uniq()

      {:error, reason} ->
        Logger.warning("SyncAccountsDispatchWorker: could not list events: #{inspect(reason)}")
        []
    end
  end
end
