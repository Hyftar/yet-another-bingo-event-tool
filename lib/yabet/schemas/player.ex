defmodule Yabet.Schemas.Player do
  @moduledoc """
  A player taking part in a bingo event.
  """

  use Ecto.Schema

  import Ecto.Changeset

  @type t :: %__MODULE__{}

  schema "players" do
    field(:username, :string)
    field(:last_updated_at, :utc_datetime)

    belongs_to(:team, Yabet.Schemas.Team)
  end

  @doc false
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(player, attrs) do
    player
    |> cast(attrs, [:username, :last_updated_at, :team_id])
    |> validate_required([:username])
    |> validate_length(:username, max: 30)
    |> assoc_constraint(:team)
  end
end
