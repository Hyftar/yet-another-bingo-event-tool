defmodule Yabet.Bingo.Validations.AssignmentMatchesEvent do
  @moduledoc """
  Refuses to approve a submission for a goal or a team of another event, or for
  a requirement that is not an item goal and so has nothing to count it towards.
  """

  use Ash.Resource.Validation

  @impl Ash.Resource.Validation
  def validate(changeset, _opts, context) do
    opts = Ash.Context.to_opts(context)
    event_id = Ash.Changeset.get_attribute(changeset, :event_id)

    with :ok <- check_team(Ash.Changeset.get_attribute(changeset, :team_id), event_id, opts) do
      check_goal(Ash.Changeset.get_attribute(changeset, :requirement_id), event_id, opts)
    end
  end

  # `present/1` already complains about a missing one.
  defp check_team(nil, _event_id, _opts), do: :ok

  defp check_team(team_id, event_id, opts) do
    case Ash.get(Yabet.Bingo.Team, team_id, opts) do
      {:ok, %{event_id: ^event_id}} -> :ok
      _other -> {:error, field: :team_id, message: "is not playing in this event"}
    end
  end

  defp check_goal(nil, _event_id, _opts), do: :ok

  defp check_goal(requirement_id, event_id, opts) do
    case Ash.get(Yabet.Bingo.Requirement, requirement_id, [load: [tile: :board]] ++ opts) do
      {:ok, %{kind: :item, tile: %{board: %{event_id: ^event_id}}}} -> :ok
      _other -> {:error, field: :requirement_id, message: "is not an item goal of this event"}
    end
  end
end
