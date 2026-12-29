defmodule Yabet.Bingo.Validations.TeamInEvent do
  @moduledoc "Refuses to put a participant on a team of another event."

  use Ash.Resource.Validation

  @impl Ash.Resource.Validation
  def validate(changeset, _opts, context) do
    event_id = Ash.Changeset.get_attribute(changeset, :event_id)

    case Ash.Changeset.fetch_change(changeset, :team_id) do
      {:ok, team_id} when not is_nil(team_id) ->
        case Ash.get(Yabet.Bingo.Team, team_id, Ash.Context.to_opts(context)) do
          {:ok, %{event_id: ^event_id}} -> :ok
          _other -> {:error, field: :team_id, message: "is not playing in this event"}
        end

      _no_team ->
        :ok
    end
  end
end
