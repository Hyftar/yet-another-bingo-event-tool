defmodule Yabet.Workers.SyncMetricGainsDispatchWorker do
  @moduledoc """
  Queues a sync for every metric that a goal of a live event depends on, and
  for a day after an event ends so its final gains are in.

  One job per metric, so a Wise Old Man failure on one is retried without
  repeating the others, and spaced out because WOM allows twenty requests a
  minute and other workers need some of those.
  """

  use Oban.Worker, queue: :default, max_attempts: 3

  alias Yabet.Bingo.Requirement
  alias Yabet.Workers.SyncMetricGainsWorker

  require Ash.Query
  require Logger

  @seconds_between_jobs 6

  # One event, once, as it is finished. See `Yabet.Bingo.Changes.SyncFinalGains`.
  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"event_id" => event_id}}) do
    case Yabet.Bingo.get_event(event_id) do
      {:ok, event} -> dispatch([event])
      {:error, _not_found} -> {:cancel, {:event_not_found, event_id}}
    end
  end

  def perform(%Oban.Job{}), do: dispatch(Yabet.Bingo.list_events_needing_gains!())

  defp dispatch(events) do
    events
    |> Enum.flat_map(&metrics/1)
    |> Enum.with_index()
    |> Enum.each(fn {{event_id, metric}, index} ->
      %{event_id: event_id, metric: metric}
      |> SyncMetricGainsWorker.new(schedule_in: index * @seconds_between_jobs)
      |> Oban.insert!()
    end)
  end

  defp metrics(event) do
    metrics =
      Requirement
      |> Ash.Query.filter(kind == :metric and tile.board.event_id == ^event.id)
      |> Ash.read!()
      |> Enum.map(& &1.metric)
      |> Enum.uniq()

    if metrics != [] and is_nil(event.wom_competition_id) do
      Logger.warning(
        "event #{event.id} has metric goals but no WOM competition to read them from"
      )

      []
    else
      Enum.map(metrics, &{event.id, &1})
    end
  end
end
