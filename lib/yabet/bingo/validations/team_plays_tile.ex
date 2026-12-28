defmodule Yabet.Bingo.Validations.TeamPlaysTile do
  @moduledoc "Refuses a team that is not competing in the event the tile belongs to."

  use Ash.Resource.Validation

  @impl Ash.Resource.Validation
  def validate(changeset, _opts, context) do
    opts = Ash.Context.to_opts(context)
    team_id = Ash.Changeset.get_attribute(changeset, :team_id)
    tile_id = Ash.Changeset.get_attribute(changeset, :tile_id)

    with {:ok, team} <- Ash.get(Yabet.Bingo.Team, team_id, opts),
         {:ok, tile} <- Ash.get(Yabet.Bingo.Tile, tile_id, [load: :board] ++ opts),
         true <- team.event_id == tile.board.event_id do
      :ok
    else
      _mismatch -> {:error, field: :team_id, message: "is not playing on this board"}
    end
  end
end
