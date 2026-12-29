defmodule Yabet.Bingo.Scoreboard do
  @moduledoc """
  Where every team stands on an event's board.

  Computed from the submissions, gains and overrides each time rather than
  stored, so un-approving a submission or editing a goal is reflected everywhere
  with nothing to recalculate. A board tops out at 36 tiles, and it takes a fixed
  number of queries whatever the size.
  """

  alias Yabet.Bingo.Progress
  alias Yabet.Bingo.RequirementTree
  alias Yabet.Bingo.Submission
  alias Yabet.Bingo.TeamMetricGain

  require Ash.Query

  @enforce_keys [:board, :teams, :trees, :results]
  defstruct [:board, :teams, :trees, :results]

  @type result :: %{
          done?: boolean(),
          forced?: boolean(),
          requirements: %{Ash.UUID.t() => Progress.status()}
        }

  @type t :: %__MODULE__{
          board: Yabet.Bingo.Board.t(),
          teams: [Yabet.Bingo.Team.t()],
          trees: %{Ash.UUID.t() => RequirementTree.t()},
          results: %{{integer(), Ash.UUID.t()} => result()}
        }

  @type standing :: %{team: Yabet.Bingo.Team.t(), tiles: non_neg_integer(), points: integer()}

  @doc "Builds the scoreboard, or `nil` when the event has no board yet."
  @spec build(Ash.UUID.t(), keyword()) :: t() | nil
  def build(event_id, opts \\ []) do
    load = [tiles: [:image_item, :overrides, requirements: [:item]]]

    case Yabet.Bingo.board_for_event!(event_id, [load: load] ++ opts) do
      nil -> nil
      board -> build_for(board, opts)
    end
  end

  @doc "How one team is doing on one tile."
  @spec result(t(), integer(), Ash.UUID.t()) :: result()
  def result(%__MODULE__{results: results}, team_id, tile_id), do: results[{team_id, tile_id}]

  @doc """
  How far a team is on a tile, in broad strokes.

  `:started` takes something that counts: an approved submission or a gain towards
  one of its goals. A submission still waiting for review does not.
  """
  @spec progress(t(), integer(), Ash.UUID.t()) :: :none | :started | :done
  def progress(%__MODULE__{} = scoreboard, team_id, tile_id) do
    %{done?: done?, requirements: requirements} = result(scoreboard, team_id, tile_id)

    cond do
      done? -> :done
      Enum.any?(requirements, fn {_id, status} -> status.current > 0 end) -> :started
      true -> :none
    end
  end

  @doc "The teams that have completed a tile."
  @spec teams_done(t(), Ash.UUID.t()) :: [Yabet.Bingo.Team.t()]
  def teams_done(%__MODULE__{} = scoreboard, tile_id) do
    Enum.filter(scoreboard.teams, &result(scoreboard, &1.id, tile_id).done?)
  end

  @doc "Teams ranked by points, then by tiles."
  @spec standings(t()) :: [standing()]
  def standings(%__MODULE__{} = scoreboard) do
    scoreboard.teams
    |> Enum.map(fn team ->
      done = Enum.filter(scoreboard.board.tiles, &result(scoreboard, team.id, &1.id).done?)
      %{team: team, tiles: length(done), points: done |> Enum.map(& &1.points) |> Enum.sum()}
    end)
    |> Enum.sort_by(&{-&1.points, -&1.tiles, &1.team.team_name})
  end

  defp build_for(board, opts) do
    teams = Yabet.Bingo.list_teams_for_event!(board.event_id, opts)
    trees = Map.new(board.tiles, &{&1.id, RequirementTree.build(&1.requirements)})
    approved = approved(board.event_id, opts)
    gains = gains(board.event_id, opts)

    results =
      for team <- teams, tile <- board.tiles, into: %{} do
        standing = %{
          approved: Map.get(approved, team.id, %{}),
          gains: Map.get(gains, team.id, %{})
        }

        {{team.id, tile.id}, result_for(tile, trees[tile.id], team, standing)}
      end

    %__MODULE__{board: board, teams: teams, trees: trees, results: results}
  end

  defp result_for(tile, tree, team, standing) do
    requirements = Progress.evaluate(tree, standing)
    forced? = Enum.any?(tile.overrides, &(&1.team_id == team.id))

    %{
      done?: forced? or requirements[tree.requirement.id].done?,
      forced?: forced?,
      requirements: requirements
    }
  end

  defp approved(event_id, opts) do
    Submission
    |> Ash.Query.filter(event_id == ^event_id and status == :approved)
    |> Ash.Query.filter(not is_nil(team_id) and not is_nil(requirement_id))
    |> Ash.Query.select([:team_id, :requirement_id, :quantity])
    |> Ash.read!(opts)
    |> Enum.group_by(& &1.team_id)
    |> Map.new(fn {team_id, submissions} ->
      {team_id, sum_by(submissions, & &1.requirement_id, & &1.quantity)}
    end)
  end

  defp gains(event_id, opts) do
    TeamMetricGain
    |> Ash.Query.filter(event_id == ^event_id)
    |> Ash.read!(opts)
    |> Enum.group_by(& &1.team_id)
    |> Map.new(fn {team_id, gains} -> {team_id, Map.new(gains, &{&1.metric, &1.gained})} end)
  end

  defp sum_by(list, key, value) do
    Enum.reduce(list, %{}, fn entry, sums ->
      Map.update(sums, key.(entry), value.(entry), &(&1 + value.(entry)))
    end)
  end
end
