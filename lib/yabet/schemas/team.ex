defmodule Yabet.Schemas.Team do
  @moduledoc """
  A team competing in a bingo event.
  """

  use Ecto.Schema

  import Ecto.Changeset

  @type t :: %__MODULE__{}

  schema "teams" do
    field(:team_name, :string)
    field(:webhook_url, :string)

    has_many(:players, Yabet.Schemas.Player)
  end

  @doc false
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(team, attrs) do
    team
    |> cast(attrs, [:team_name, :webhook_url])
    |> validate_required([:team_name])
    |> validate_length(:team_name, max: 50)
  end
end
