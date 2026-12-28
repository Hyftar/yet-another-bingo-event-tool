defmodule Yabet.Bingo.MoveRequirement do
  @moduledoc """
  Moves a requirement to a place in a group, which is what a drag and drop is.

  Runs under a lock on the tile's root group. A move rewrites the positions of a
  whole set of siblings, so two at once could interleave; worse, two admins
  dragging groups into each other could each pass the cycle check and between
  them detach both from the tile.
  """

  alias Yabet.Bingo.Requirement
  alias Yabet.Bingo.RequirementTree

  require Ash.Query

  @type error :: :not_found | :is_root | :not_a_group | :different_tile | :inside_itself

  @doc "Puts requirement `id` at `index` among the children of `parent_id`."
  @spec run(Ash.UUID.t(), Ash.UUID.t(), non_neg_integer(), keyword()) ::
          :ok | {:error, error() | term()}
  def run(id, parent_id, index, opts \\ []) do
    # Refusals are returned as values, not errors, so `Ash.transact/3` does not
    # wrap them. Nothing has been written by the time one is found. `opts` stays
    # out of the transaction, which refuses any option it does not know, an actor
    # included.
    Requirement
    |> Ash.transact(fn ->
      with {:ok, requirement} <- fetch(id, opts),
           siblings = lock_tile(requirement.tile_id, opts),
           :ok <- check(siblings, id, parent_id) do
        place(siblings, id, parent_id, index, opts)
        :moved
      else
        {:error, reason} -> {:refused, reason}
      end
    end)
    |> case do
      {:ok, :moved} -> :ok
      {:ok, {:refused, reason}} -> {:error, reason}
      {:error, reason} -> {:error, reason}
    end
  end

  defp fetch(id, opts) do
    case Requirement |> Ash.Query.filter(id == ^id) |> Ash.read_one!(opts) do
      nil -> {:error, :not_found}
      requirement -> {:ok, requirement}
    end
  end

  # Locks first and reads second, so what the checks see is what the lock guards.
  defp lock_tile(tile_id, opts) do
    Requirement
    |> Ash.Query.filter(tile_id == ^tile_id and is_nil(parent_id))
    |> Ash.Query.lock(:for_update)
    |> Ash.read_one!(opts)

    Requirement
    |> Ash.Query.filter(tile_id == ^tile_id)
    |> Ash.read!(opts)
  end

  defp check(requirements, id, parent_id) do
    moved = Enum.find(requirements, &(&1.id == id))
    parent = Enum.find(requirements, &(&1.id == parent_id))

    cond do
      is_nil(moved) -> {:error, :not_found}
      is_nil(moved.parent_id) -> {:error, :is_root}
      is_nil(parent) -> {:error, :different_tile}
      parent.kind != :group -> {:error, :not_a_group}
      parent_id in RequirementTree.subtree_ids(requirements, id) -> {:error, :inside_itself}
      true -> :ok
    end
  end

  # Only the destination is renumbered. The gap left behind in the old group does
  # no harm: positions are compared, never counted.
  defp place(requirements, id, parent_id, index, opts) do
    moved = Enum.find(requirements, &(&1.id == id))

    requirements
    |> Enum.filter(&(&1.parent_id == parent_id and &1.id != id))
    |> RequirementTree.sort()
    |> List.insert_at(max(index, 0), moved)
    |> Enum.with_index()
    |> Enum.reject(fn {node, position} ->
      node.parent_id == parent_id and node.position == position
    end)
    |> Enum.each(fn {node, position} ->
      node
      |> Ash.Changeset.for_update(:place, %{parent_id: parent_id, position: position}, opts)
      |> Ash.update!()
    end)
  end
end
