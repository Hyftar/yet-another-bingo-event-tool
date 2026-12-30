defmodule Yabet.Workers.CompetitionJob do
  @moduledoc """
  How the jobs about an event's Wise Old Man competition end.

  Gives up right away on what a retry cannot change. Once it has given up, the reason is
  saved on the event, and taken off again by the next one that works.
  """

  alias Yabet.Bingo
  alias Yabet.Bingo.CompetitionProblem
  alias Yabet.Bingo.RosterNotifier
  alias Yabet.WOM.Failure

  require Logger

  @doc "Notes that it worked, for whoever is looking at the event."
  @spec succeeded(Ash.UUID.t()) :: :ok
  def succeeded(event_id), do: note(event_id, nil)

  @doc "`not_found` as for `Yabet.Bingo.CompetitionProblem.new/2`."
  @spec failed(Oban.Job.t(), term(), :gone | :no_group) ::
          {:cancel, term()} | {:error, term()} | {:snooze, pos_integer()}
  def failed(job, reason, not_found) do
    cond do
      # Somebody else is using up the allowance, which is no fault of this job.
      Failure.kind(reason) == :rate_limited ->
        {:snooze, 60}

      retry?(reason) and job.attempt < job.max_attempts ->
        {:error, reason}

      true ->
        event_id = job.args["event_id"]
        problem = CompetitionProblem.new(reason, not_found)
        Logger.warning("#{job.worker} gave up on event #{event_id}: #{inspect(problem)}")
        note(event_id, problem)
        if retry?(reason), do: {:error, reason}, else: {:cancel, reason}
    end
  end

  # These are ours, not something WOM answered.
  defp retry?({:unrecognised, _names}), do: false
  defp retry?(reason), do: not is_atom(reason) and Failure.temporary?(reason)

  defp note(event_id, problem) do
    case Bingo.get_event(event_id) do
      {:ok, %{wom_competition_problem: ^problem}} -> :ok
      {:ok, event} -> Bingo.note_competition_problem!(event, problem)
      {:error, _gone} -> :ok
    end

    RosterNotifier.broadcast(event_id)
    :ok
  end
end
