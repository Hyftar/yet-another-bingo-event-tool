defmodule Yabet.Workers.RefreshAccountWorker do
  @moduledoc """
  Has WOM read an account's stats off the hiscores again, and records them.

  Registering an account stores whatever WOM last saw, and for somebody nobody has
  looked up in a year that is a year old. Teams are balanced on these numbers, so
  each registration queues one of these behind it.

  Unlike `Yabet.Workers.SyncAccountWorker`, which reads what WOM has, this makes WOM
  go and look. It is skipped for an account WOM updated within the hour.

  Once the stats are in, a `Yabet.Workers.SyncActivityWorker` follows.
  """

  use Oban.Worker,
    queue: :default,
    max_attempts: 5,
    unique: [period: :infinity, states: :incomplete]

  alias Yabet.Bingo.ParticipantAccount
  alias Yabet.Bingo.RosterNotifier
  alias Yabet.Osrs
  alias Yabet.Workers.SyncActivityWorker

  require Ash.Query
  require Logger

  # Two requests each, with the activity that follows. WOM allows 20 a minute without an
  # API key, and other workers need some.
  @seconds_between_jobs 8
  @fresh_seconds 3600

  @doc "Queues a refresh of one account."
  @spec enqueue(Ash.Resource.record()) :: {:ok, Oban.Job.t()} | {:error, term()}
  def enqueue(account), do: %{osrs_account_id: account.id} |> new() |> Oban.insert()

  @doc "Queues a refresh of every account playing in an event, spaced out. Returns how many."
  @spec enqueue_event(Ash.UUID.t(), keyword()) :: non_neg_integer()
  def enqueue_event(event_id, opts \\ []), do: enqueue_events([event_id], opts)

  @doc "The same for several events, with an account that plays in more than one queued once."
  @spec enqueue_events([Ash.UUID.t()], keyword()) :: non_neg_integer()
  def enqueue_events(event_ids, opts \\ []) do
    ParticipantAccount
    |> Ash.Query.filter(event_id in ^event_ids and participant.status == :active)
    |> Ash.read!(opts)
    |> Enum.map(& &1.osrs_account_id)
    |> Enum.uniq()
    |> Enum.with_index(fn account_id, index ->
      %{osrs_account_id: account_id}
      |> new(schedule_in: index * @seconds_between_jobs)
      |> Oban.insert!()
    end)
    |> length()
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"osrs_account_id" => account_id}}) do
    case Osrs.get_account(account_id, load: [:current_snapshot]) do
      {:ok, account} -> refresh_unless_fresh(account)
      {:error, _not_found} -> {:cancel, {:account_not_found, account_id}}
    end
  end

  # Told either way: what made it fresh may not have been on anybody's screen.
  defp refresh_unless_fresh(account) do
    if fresh?(account), do: done(account), else: refresh(account)
  end

  defp done(account) do
    SyncActivityWorker.enqueue(account)
    RosterNotifier.broadcast_account(account.id)
  end

  defp fresh?(%{current_snapshot: nil}), do: false
  defp fresh?(%{wom_updated_at: nil}), do: false

  defp fresh?(%{wom_updated_at: updated_at}) do
    DateTime.diff(DateTime.utc_now(), updated_at) < @fresh_seconds
  end

  defp refresh(account) do
    case Osrs.refresh_account(account) do
      {:ok, account} ->
        done(account)

      # Somebody else is using up the allowance, which is no fault of this job.
      {:error, {:rate_limited, _message}} ->
        {:snooze, 60}

      {:error, {reason, _message}} when reason in [:not_found, :bad_request] ->
        Logger.warning("RefreshAccountWorker: WOM refused #{account.wom_player_id} (#{reason})")
        {:cancel, {reason, account.wom_player_id}}

      # The player asked WOM not to track them.
      {:error, {:unexpected_status, 403, _body}} ->
        Logger.warning("RefreshAccountWorker: WOM may not share #{account.wom_player_id}")
        {:cancel, {:forbidden, account.wom_player_id}}

      {:error, reason} ->
        {:error, reason}
    end
  end
end
