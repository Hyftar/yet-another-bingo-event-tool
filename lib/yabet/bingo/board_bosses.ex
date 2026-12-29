defmodule Yabet.Bingo.BoardBosses do
  @moduledoc """
  The bosses an event's board sends players to.

  Read from its goals: a metric goal on a boss names it outright, and an item goal
  counts for the bosses whose collection log page the item is on.
  """

  alias Yabet.Bingo.Requirement
  alias Yabet.Osrs.BossLog
  alias Yabet.Osrs.Metric

  require Ash.Query

  @doc "Their metrics, in alphabetical order. Empty without a board, or without bosses on it."
  @spec list(Ash.UUID.t(), keyword()) :: [String.t()]
  def list(event_id, opts \\ []) do
    Requirement
    |> Ash.Query.filter(kind != :group and tile.board.event_id == ^event_id)
    |> Ash.Query.load(:item)
    |> Ash.read!(opts)
    |> Enum.flat_map(&bosses/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp bosses(%{kind: :metric, metric: metric}) do
    if Metric.kind(metric) == :boss, do: [metric], else: []
  end

  defp bosses(%{kind: :item, item: item}), do: BossLog.bosses(item.collection_log_tabs)
end
