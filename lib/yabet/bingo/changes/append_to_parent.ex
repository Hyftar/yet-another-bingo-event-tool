defmodule Yabet.Bingo.Changes.AppendToParent do
  @moduledoc """
  Puts a new requirement at the end of the group named by `parent_id`.

  The tile is taken from the parent, so the two cannot disagree. The parent is
  locked first, which keeps two admins adding to one group from being handed the
  same position.
  """

  use Ash.Resource.Change

  alias Yabet.Bingo.Requirement

  require Ash.Query

  @impl Ash.Resource.Change
  def change(changeset, _opts, context) do
    Ash.Changeset.before_action(changeset, fn changeset ->
      opts = Ash.Context.to_opts(context)

      case lock_group(Ash.Changeset.get_attribute(changeset, :parent_id), opts) do
        nil ->
          Ash.Changeset.add_error(changeset, field: :parent_id, message: "is not a group")

        parent ->
          changeset
          |> Ash.Changeset.force_change_attribute(:tile_id, parent.tile_id)
          |> Ash.Changeset.force_change_attribute(:position, next_position(parent, opts))
      end
    end)
  end

  defp lock_group(nil, _opts), do: nil

  defp lock_group(id, opts) do
    Requirement
    |> Ash.Query.filter(id == ^id and kind == :group)
    |> Ash.Query.lock(:for_update)
    |> Ash.read_one!(opts)
  end

  defp next_position(parent, opts) do
    Requirement
    |> Ash.Query.filter(parent_id == ^parent.id)
    |> Ash.max!(:position, opts)
    |> case do
      nil -> 0
      last -> last + 1
    end
  end
end
