defmodule Yabet.Workers.UpdateCompetitionWorker do
  @moduledoc """
  Asks WOM to refresh every outdated participant of an event's competition.

  WOM computes gains from the snapshots it already holds, so without this the
  standings drift further behind the game the longer the event runs.

  WOM queues the updates and returns immediately, so players trickle in over the
  following minutes rather than being current the moment this job finishes.

  Needs the competition's id and verification code, both settings of the event.
  """

  use Oban.Worker, queue: :default, max_attempts: 3

  alias Yabet.Bingo
  alias Yabet.Bingo.CompetitionCode
  alias Yabet.WOM.Competitions

  require Logger

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"event_id" => event_id}}) do
    case Bingo.get_event(event_id) do
      {:ok, %{wom_competition_id: nil}} -> {:cancel, :no_competition}
      {:ok, event} -> refresh(event)
      {:error, _not_found} -> {:cancel, {:event_not_found, event_id}}
    end
  end

  defp refresh(event) do
    case CompetitionCode.fetch(event) do
      {:ok, code} ->
        event.wom_competition_id |> Competitions.update_all(code) |> outcome(event)

      # Neither will start working on retry.
      {:error, :no_code} ->
        warn(event, "it has no verification code. Add it to the event's settings")
        {:cancel, :no_code}

      {:error, :unreadable_code} ->
        warn(
          event,
          "its verification code was saved with another CLOAK_KEY. Enter it again in the event's settings"
        )

        {:cancel, :unreadable_code}
    end
  end

  defp outcome({:ok, body}, event) do
    Logger.info(
      "UpdateCompetitionWorker: queued updates for competition " <>
        "#{event.wom_competition_id}: #{message(body)}"
    )

    :ok
  end

  # Mostly that nobody is outdated, which is nothing to warn about.
  defp outcome({:error, {:bad_request, message}}, event) do
    Logger.info(
      "UpdateCompetitionWorker: nothing to update for competition " <>
        "#{event.wom_competition_id}: #{message}"
    )

    {:cancel, {:bad_request, event.wom_competition_id}}
  end

  defp outcome({:error, {:not_found, _message}}, event) do
    warn(event, "WOM has no such competition")
    {:cancel, {:not_found, event.wom_competition_id}}
  end

  defp outcome({:error, {:unexpected_status, 403, _body}}, event) do
    warn(event, "WOM says the verification code in the event's settings is not the right one")
    {:cancel, {:wrong_code, event.wom_competition_id}}
  end

  # Rate limits, WOM outages and transport blips are worth another attempt.
  defp outcome({:error, reason}, _event), do: {:error, reason}

  defp warn(event, why) do
    Logger.warning(
      "UpdateCompetitionWorker: competition #{event.wom_competition_id} of event " <>
        "#{event.id} was not refreshed: #{why}"
    )
  end

  defp message(%{"message" => message}) when is_binary(message), do: message
  defp message(body), do: inspect(body)
end
