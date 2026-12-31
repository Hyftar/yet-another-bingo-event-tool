defmodule Yabet.Bingo.Progress do
  @moduledoc """
  Works out how far one team is through one tile's requirements.

  Pure: it takes the tree and the numbers, and knows nothing about where either
  came from. `Yabet.Bingo.Scoreboard` does the fetching.
  """

  alias Yabet.Bingo.RequirementTree

  @type status :: %{done?: boolean(), current: non_neg_integer(), target: non_neg_integer()}

  @typedoc "Approved quantities by requirement id, and gains by metric, for one team."
  @type standing :: %{
          approved: %{optional(Ash.UUID.t()) => non_neg_integer()},
          gains: %{optional(String.t()) => non_neg_integer()}
        }

  @doc """
  The status of every requirement in the tree, by id.

  A group's `current` is how many of its children are done. Under `:total` a goal
  counts once for every time it was reached, so three of an item asked for once
  are three, and four of one asked for in twos are two. A group nested in it is
  done or not, and counts once.

  An empty group is never done: "all of nothing" is true in logic, and on a board
  it is a tile somebody has not finished writing.
  """
  @spec evaluate(RequirementTree.t(), standing()) :: %{Ash.UUID.t() => status()}
  def evaluate(%{requirement: %{kind: :group} = group, children: children}, standing) do
    below = Enum.reduce(children, %{}, &Map.merge(&2, evaluate(&1, standing)))
    current = children |> Enum.map(&worth(group, &1, below[&1.requirement.id])) |> Enum.sum()
    target = needed(group, length(children))

    Map.put(below, group.id, %{
      done?: children != [] and current >= target,
      current: current,
      target: target
    })
  end

  def evaluate(%{requirement: %{kind: :item} = goal}, standing) do
    goal_status(goal, Map.get(standing.approved, goal.id, 0), goal.quantity)
  end

  def evaluate(%{requirement: %{kind: :metric} = goal}, standing) do
    goal_status(goal, Map.get(standing.gains, goal.metric, 0), goal.target)
  end

  defp needed(%{operator: :and}, child_count), do: child_count
  defp needed(%{operator: :or}, _child_count), do: 1

  defp needed(%{operator: operator, required_count: count}, _child_count)
       when operator in [:count, :total],
       do: count || 1

  # What a child adds to the `current` of the group it sits in.
  defp worth(%{operator: :total}, %{requirement: %{kind: kind}}, status) when kind != :group,
    do: div(status.current, status.target)

  defp worth(_group, _child, %{done?: true}), do: 1
  defp worth(_group, _child, _status), do: 0

  defp goal_status(goal, current, target) do
    %{goal.id => %{done?: current >= target, current: current, target: target}}
  end
end
