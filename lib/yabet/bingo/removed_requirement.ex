defmodule Yabet.Bingo.RemovedRequirement do
  @moduledoc """
  A goal or group taken off a tile, held on to so that it can be put back.

  Holds everything that was nested in it, and which submissions were assigned to
  any of it: the database clears those assignments along with the goal. Nothing is
  stored, so it lasts as long as whoever is holding it.
  """

  alias Yabet.Bingo.Requirement
  alias Yabet.Bingo.RequirementTree
  alias Yabet.Bingo.Submission

  require Ash.Query

  @enforce_keys [:requirements, :submissions]
  defstruct [:requirements, :submissions]

  @type t :: %__MODULE__{
          requirements: [Requirement.t(), ...],
          submissions: %{Ash.UUID.t() => Ash.UUID.t()}
        }

  @kept [
    :id,
    :kind,
    :position,
    :operator,
    :required_count,
    :quantity,
    :metric,
    :target,
    :tile_id,
    :parent_id,
    :item_id,
    :inserted_at
  ]

  @doc "Removes `requirement` and everything in it, returning what `restore/2` needs."
  @spec remove(Requirement.t(), keyword()) :: {:ok, t()} | {:error, term()}
  def remove(requirement, opts \\ []) do
    Ash.transact(Requirement, fn ->
      lock_tile(requirement.tile_id, opts)
      removed = capture(requirement, opts)

      with :ok <- Yabet.Bingo.remove_requirement(requirement, opts), do: removed
    end)
  end

  @doc """
  Puts it back where it was, ids included.

  Fails when the group it was in is gone, and then changes nothing.
  """
  @spec restore(t(), keyword()) :: :ok | {:error, term()}
  def restore(%__MODULE__{} = removed, opts \\ []) do
    [Requirement, Submission]
    |> Ash.transact(fn ->
      with :ok <- each(removed.requirements, &recreate(&1, opts)) do
        each(removed.submissions, &reassign(&1, opts))
      end
    end)
    |> case do
      {:ok, _done} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  # So that nothing is added to or dragged out of it between being captured and
  # being deleted. The root comes first, as it does in `Yabet.Bingo.MoveRequirement`,
  # or the two could each end up waiting for the other.
  defp lock_tile(tile_id, opts) do
    of_tile = Requirement |> Ash.Query.filter(tile_id == ^tile_id) |> Ash.Query.lock(:for_update)

    of_tile |> Ash.Query.filter(is_nil(parent_id)) |> Ash.read!(opts)
    Ash.read!(of_tile, opts)
  end

  # `subtree_ids/2` lists parents before their children, which is also the order
  # they have to be created in.
  defp capture(requirement, opts) do
    requirements =
      Requirement
      |> Ash.Query.filter(tile_id == ^requirement.tile_id)
      |> Ash.Query.load(:item)
      |> Ash.read!(opts)

    ids = RequirementTree.subtree_ids(requirements, requirement.id)
    by_id = Map.new(requirements, &{&1.id, &1})

    submissions =
      Submission
      |> Ash.Query.filter(requirement_id in ^ids)
      |> Ash.Query.select([:requirement_id])
      |> Ash.read!(opts)

    %__MODULE__{
      requirements: Enum.map(ids, &Map.get(by_id, &1, requirement)),
      submissions: Map.new(submissions, &{&1.id, &1.requirement_id})
    }
  end

  defp recreate(requirement, opts) do
    Requirement
    |> Ash.Changeset.for_create(:restore, %{fields: Map.take(requirement, @kept)}, opts)
    |> Ash.create()
  end

  # One assigned elsewhere in the meantime stays there.
  defp reassign({id, requirement_id}, opts) do
    Submission
    |> Ash.Query.filter(id == ^id and is_nil(requirement_id))
    |> Ash.Query.lock(:for_update)
    |> Ash.read_one!(opts)
    |> case do
      nil ->
        {:ok, nil}

      submission ->
        submission
        |> Ash.Changeset.for_update(:reassign, %{requirement_id: requirement_id}, opts)
        |> Ash.update()
    end
  end

  defp each(entries, fun) do
    Enum.reduce_while(entries, :ok, fn entry, :ok ->
      case fun.(entry) do
        {:ok, _record} -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end
end
