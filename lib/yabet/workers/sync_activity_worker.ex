defmodule Yabet.Workers.SyncActivityWorker do
  @moduledoc """
  Looks up on which of the last days an account was played, for balancing teams.

  Queued by `Yabet.Workers.RefreshAccountWorker` once it is done, and only then: WOM takes
  this request by name alone, and does not say whose answer it gives. Right after a
  refresh the name we have is the one the account goes by.
  """

  use Oban.Worker,
    queue: :default,
    max_attempts: 5,
    unique: [period: :infinity, states: :incomplete]

  alias Yabet.Bingo.RosterNotifier
  alias Yabet.Osrs
  alias Yabet.WOM.Failure

  require Logger

  @fresh_seconds 3600

  @spec enqueue(Ash.Resource.record()) :: {:ok, Oban.Job.t()} | {:error, term()}
  def enqueue(account), do: %{osrs_account_id: account.id} |> new() |> Oban.insert()

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"osrs_account_id" => account_id}}) do
    case Osrs.get_account(account_id) do
      {:ok, account} -> if fresh?(account), do: :ok, else: sync(account)
      {:error, _not_found} -> {:cancel, {:account_not_found, account_id}}
    end
  end

  defp fresh?(%{activity_synced_at: nil}), do: false

  defp fresh?(%{activity_synced_at: synced_at}) do
    DateTime.diff(DateTime.utc_now(), synced_at) < @fresh_seconds
  end

  defp sync(account) do
    with {:ok, _account} <- Osrs.sync_activity(account) do
      RosterNotifier.broadcast_account(account.id)
    else
      {:error, reason} -> failed(account, reason)
    end
  end

  defp failed(account, reason) do
    cond do
      # Somebody else is using up the allowance, which is no fault of this job.
      Failure.kind(reason) == :rate_limited ->
        {:snooze, 60}

      Failure.temporary?(reason) ->
        {:error, reason}

      true ->
        Logger.warning(
          "SyncActivityWorker: nothing for #{account.wom_player_id}: #{inspect(reason)}"
        )

        {:cancel, reason}
    end
  end
end
