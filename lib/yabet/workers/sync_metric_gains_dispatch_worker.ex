defmodule Yabet.Workers.SyncMetricGainsDispatchWorker do
  @moduledoc """
  Queues a sync of the metric gains of every live event with metric goals, and
  for a day after an event ends so its final gains are in.

  One job per event, which reads all of its metrics in one request, so that a failure on
  one event does not hold up the others. Spaced out because WOM allows twenty requests a
  minute and other workers need some of those.
  """

  use Oban.Worker, queue: :default, max_attempts: 3

  alias Yabet.Bingo.BoardMetrics
  alias Yabet.Workers.SyncMetricGainsWorker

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
    |> Enum.filter(&readable?/1)
    |> Enum.with_index()
    |> Enum.each(fn {event, index} ->
      %{event_id: event.id}
      |> SyncMetricGainsWorker.new(schedule_in: index * @seconds_between_jobs)
      |> Oban.insert!()
    end)
  end

  defp readable?(event) do
    cond do
      BoardMetrics.list(event.id) == [] ->
        false

      is_nil(event.wom_competition_id) ->
        Logger.warning(
          "event #{event.id} has metric goals but no WOM competition to read them from"
        )

        false

      true ->
        true
    end
  end
end
