defmodule Yabet.BingoTools.MetricSummarizer do
  @moduledoc """
  Summarizes a team's progress towards a metric target.

  The gains come from the WOM competition named by the `WOM_COMPETITION_ID`
  environment variable, viewed as the metric being summarized: WOM recomputes
  every participant's progress for the requested metric, so a single competition
  can back every tile on the board.
  """

  alias Yabet.Repo
  alias Yabet.Schemas.Team
  alias Yabet.WOM.Competitions

  require IEx

  @competition_id_var "WOM_COMPETITION_ID"
  @top_earners 5

  @type earner :: %{name: String.t(), gained: integer()}

  @doc """
  Builds a text summary of `team`'s progress towards `target` for `metric`.

  Team players who are not in the competition, or who have not gained anything
  yet, count as zero.

      iex> Yabet.BingoTools.MetricSummarizer.summarize(team, :zulrah, 500)
      {:ok, "Rum Runners — Zulrah\\nProgress: 314 / 500 (62.8%)\\n..."}

  Returns `{:error, reason}` if `WOM_COMPETITION_ID` is unset or malformed, or
  if the WOM request fails (see `t:Yabet.WOM.Client.error/0`).
  """
  @spec summarize(Team.t(), atom() | String.t(), integer()) ::
          {:ok, String.t()} | {:error, term()}
  def summarize(team, metric, target) do
    with {:ok, competition_id} <- competition_id(),
         {:ok, details} <- Competitions.details(competition_id, metric: metric) do
      team = Repo.preload(team, :players)
      earners = earners(team, details)

      {:ok, render(metric, target, earners)}
    end
  end

  defp competition_id do
    case System.get_env(@competition_id_var) do
      nil ->
        {:error, {:missing_env, @competition_id_var}}

      value ->
        case Integer.parse(value) do
          {id, ""} -> {:ok, id}
          _otherwise -> {:error, {:invalid_env, @competition_id_var, value}}
        end
    end
  end

  # WOM stores usernames lowercased and space separated, so both sides are
  # normalized before matching rather than compared as typed.
  @spec earners(Team.t(), map()) :: [earner()]
  defp earners(team, details) do
    participations =
      details
      |> Map.get("participations", [])
      |> Map.new(fn data -> {normalize(data["player"]["displayName"]), data} end)

    Enum.map(team.players, fn player ->
      case Map.fetch(participations, normalize(player.username)) do
        {:ok, participation} ->
          %{
            name: participation["player"]["displayName"],
            gained: participation["progress"]["gained"] || 0
          }

        :error ->
          %{name: player.username, gained: 0}
      end
    end)
  end

  defp normalize(username) do
    username
    |> String.replace("_", " ")
    |> String.trim()
    |> String.downcase()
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

  defp percentage(total, target) when total > target, do: "COMPLETED!"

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
