defmodule Yabet.Bingo.RequirementTree do
  @moduledoc """
  Nests the flat list of requirements a tile is stored as.
  """

  alias Yabet.Bingo.Requirement

  @type t :: %{requirement: Requirement.t(), children: [t()]}

  @doc "The tile's requirements as a tree. `nil` when the list has no root."
  @spec build([Requirement.t()]) :: t() | nil
  def build(requirements) do
    by_parent = Enum.group_by(requirements, & &1.parent_id)

    case by_parent do
      %{nil => [root | _none]} -> nest(root, by_parent)
      _no_root -> nil
    end
  end

  @doc "The ids of `id` and everything under it."
  @spec subtree_ids([Requirement.t()], Ash.UUID.t()) :: [Ash.UUID.t()]
  def subtree_ids(requirements, id) do
    by_parent = Enum.group_by(requirements, & &1.parent_id, & &1.id)
    collect(id, by_parent)
  end

  @doc "Siblings in display order."
  @spec sort([Requirement.t()]) :: [Requirement.t()]
  def sort(requirements) do
    Enum.sort_by(requirements, &{&1.position, DateTime.to_unix(&1.inserted_at, :microsecond)})
  end

  defp nest(requirement, by_parent) do
    children =
      by_parent |> Map.get(requirement.id, []) |> sort() |> Enum.map(&nest(&1, by_parent))

    %{requirement: requirement, children: children}
  end

  defp collect(id, by_parent) do
    [id | by_parent |> Map.get(id, []) |> Enum.flat_map(&collect(&1, by_parent))]
  end
end
