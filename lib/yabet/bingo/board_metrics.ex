defmodule Yabet.Bingo.BoardMetrics do
  @moduledoc """
  The Wise Old Man metrics that the goals on an event's board are about.
  """

  alias Yabet.Bingo.Requirement

  require Ash.Query

  @doc "In alphabetical order. Empty without a board, or without metric goals on it."
  @spec list(Ash.UUID.t(), keyword()) :: [String.t()]
  def list(event_id, opts \\ []) do
    Requirement
    |> Ash.Query.filter(kind == :metric and tile.board.event_id == ^event_id)
    |> Ash.read!(opts)
    |> Enum.map(& &1.metric)
    |> Enum.uniq()
    |> Enum.sort()
  end
end
