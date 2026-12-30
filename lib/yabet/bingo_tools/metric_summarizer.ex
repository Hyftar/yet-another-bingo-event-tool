defmodule Yabet.BingoTools.MetricSummarizer do
  @moduledoc """
  Summarizes a team's progress towards a metric target.

  The gains come from the WOM competition named by the `WOM_COMPETITION_ID`
  environment variable, viewed as the metric being summarized: WOM recomputes
  every participant's progress for the requested metric, so a single competition
  can back every tile on the board.
  """

  alias Yabet.Osrs.Username
  alias Yabet.Repo
  alias Yabet.Schemas.Team
  alias Yabet.WOM
  alias Yabet.WOM.Competitions
  alias Yabet.WOM.Participation

  @top_earners 5

  @type earner :: %{name: String.t(), gained: integer()}

  @doc """
  Builds a text summary of `team`'s progress towards `target` for `metric`.

  Team players who are not in the competition, or who have not gained anything
  yet, count as zero.

      iex> Yabet.BingoTools.MetricSummarizer.summarize(team, :zulrah, 500)
      {:ok, "Zulrah\\nProgress: 314 / 500 (62.8%)\\n..."}

  Returns `{:error, reason}` if `WOM_COMPETITION_ID` is unset or malformed, or
  if the WOM request fails (see `t:Yabet.WOM.Client.error/0`) or its answer lacks the gains.
  """
  @spec summarize(Team.t(), atom() | String.t(), integer()) ::
          {:ok, String.t()} | {:error, term()}
  def summarize(team, metric, target) do
    team = Repo.preload(team, :players)

    with {:ok, competition_id} <- WOM.competition_id(),
         {:ok, details} <- Competitions.details(competition_id, metrics: [metric]),
         {:ok, earners} <- earners(team, details, metric) do
      {:ok, render(metric, target, earners)}
    end
  end

  # WOM stores usernames lowercased and space separated, so both sides go through
  # `Yabet.Osrs.Username.normalize/1` before matching rather than being compared
  # as typed.
  @spec earners(Team.t(), map(), atom() | String.t()) :: {:ok, [earner()]} | {:error, term()}
  defp earners(team, %{"participations" => participations}, metric) do
    participations =
      Map.new(participations, fn data ->
        {Username.normalize(data["player"]["displayName"]), data}
      end)

    earners =
      Enum.map(team.players, fn player ->
        participation = participations[Username.normalize(player.username)]
        earner(player, participation, metric)
      end)

    with nil <- Enum.find(earners, &match?({:error, _reason}, &1)), do: {:ok, earners}
  end

  defp earners(_team, _unexpected, _metric), do: {:error, :unexpected_body}

  defp earner(player, nil, _metric), do: %{name: player.username, gained: 0}

  defp earner(_player, participation, metric) do
    with {:ok, gained} <- Participation.gained(participation, metric),
         do: %{name: participation["player"]["displayName"], gained: gained}
  end

  defp render(metric, target, earners) do
    total = earners |> Enum.map(& &1.gained) |> Enum.sum()

    """
    ## #{humanize(metric)}
    ### Progress: #{number(total)} / #{number(target)} (#{percentage(total, target)})

    ### Top #{@top_earners} earners:
    #{top_earners(earners)}\
    """
  end

  defp top_earners(earners) do
    earners
    |> Enum.reject(&(&1.gained <= 0))
    |> Enum.sort_by(& &1.gained, :desc)
    |> Enum.take(@top_earners)
    |> case do
      [] ->
        "  No gains yet."

      top ->
        top
        |> Enum.with_index(1)
        |> Enum.map_join("\n", fn {earner, rank} ->
          "  #{rank}. #{earner.name} - #{number(earner.gained)}"
        end)
    end
  end

  defp percentage(_total, target) when target <= 0, do: "no target"

  defp percentage(total, target) when total >= target, do: "COMPLETED!"

  defp percentage(total, target) do
    percentage = total / target * 100
    "#{:erlang.float_to_binary(percentage, decimals: 1)}%"
  end

  defp humanize(metric) do
    metric
    |> to_string()
    |> String.split("_")
    |> Enum.map_join(" ", &String.capitalize/1)
  end

  # 3854836 -> "3,854,836"
  defp number(value) do
    value
    |> Integer.to_string()
    |> String.graphemes()
    |> Enum.reverse()
    |> Enum.chunk_every(3)
    |> Enum.map_join(",", &Enum.join/1)
    |> String.reverse()
  end
end
