defmodule Yabet.Workers.UpdateCompetitionWorker do
  @moduledoc """
  Asks WOM to refresh every outdated participant of the bingo competition.

  WOM computes gains from the snapshots it already holds, so without this the
  standings drift further behind the game the longer the event runs.

  WOM queues the updates and returns immediately, so players trickle in over the
  following minutes rather than being current the moment this job finishes.

  Needs `WOM_COMPETITION_ID` and `WOM_VERIFICATION_CODE`.
  """

  use Oban.Worker, queue: :default, max_attempts: 3

  alias Yabet.WOM
  alias Yabet.WOM.Competitions

  require Logger

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    with {:ok, competition_id} <- WOM.competition_id(),
         {:ok, verification_code} <- WOM.verification_code() do
      update_all(competition_id, verification_code)
    else
      # Missing or malformed configuration will not start working on retry.
      {:error, reason} ->
        Logger.warning("UpdateCompetitionWorker: not configured (#{inspect(reason)})")

        {:cancel, reason}
    end
  end

  defp update_all(competition_id, verification_code) do
    case Competitions.update_all(competition_id, verification_code) do
      {:ok, body} ->
        Logger.info(
          "UpdateCompetitionWorker: queued updates for competition " <>
            "#{competition_id}: #{message(body)}"
        )

        :ok

      # A rejected verification code or a deleted competition is permanent, so
      # there is no point spending the remaining attempts on it.
      {:error, {reason, _message}} when reason in [:bad_request, :not_found] ->
        Logger.warning(
          "UpdateCompetitionWorker: WOM rejected the update for competition " <>
            "#{competition_id} (#{reason})"
        )

        {:cancel, {reason, competition_id}}

      # Rate limits, WOM outages and transport blips are worth another attempt.
      {:error, reason} ->
        {:error, reason}
    end
  end

  defp message(%{"message" => message}) when is_binary(message), do: message
  defp message(body), do: inspect(body)
end
