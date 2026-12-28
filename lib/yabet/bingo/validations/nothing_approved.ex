defmodule Yabet.Bingo.Validations.NothingApproved do
  @moduledoc """
  Refuses to remove a requirement while approved submissions count towards it or
  towards anything nested in it.

  Deleting the goal would leave those approvals counting for nothing, with no
  sign on the board that they ever did.
  """

  use Ash.Resource.Validation

  alias Yabet.Bingo.Requirement
  alias Yabet.Bingo.RequirementTree
  alias Yabet.Bingo.Submission

  require Ash.Query

  @impl Ash.Resource.Validation
  def validate(changeset, _opts, context) do
    opts = Ash.Context.to_opts(context)
    requirement = changeset.data

    ids =
      Requirement
      |> Ash.Query.filter(tile_id == ^requirement.tile_id)
      |> Ash.read!(opts)
      |> RequirementTree.subtree_ids(requirement.id)

    Submission
    |> Ash.Query.filter(requirement_id in ^ids and status == :approved)
    |> Ash.exists?(opts)
    |> case do
      false -> :ok
      true -> {:error, field: :id, message: "has approved submissions"}
    end
  end
end
