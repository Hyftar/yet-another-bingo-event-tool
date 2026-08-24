defmodule Yabet.Schemas.Team do
  @moduledoc """
  A team competing in a bingo event.

  Superseded by `Yabet.Bingo.Team`, which is the Ash resource over the same
  table. This one survives because `Yabet.Workers.DaySummaryWorker` and its
  dispatcher still read through it, and rewriting a working summary path was not
  worth bundling into the participant schema change.

  TODO: move the summary workers onto `Yabet.Bingo.Team` and delete this.
  """

  use Ecto.Schema

  import Ecto.Changeset

  @type t :: %__MODULE__{}

  schema "teams" do
    field(:team_name, :string)
    field(:webhook_url, :string)
    field(:event_id, Ecto.UUID)

    has_many(:players, Yabet.Schemas.Player)
  end

  @doc false
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(team, attrs) do
    team
    |> cast(attrs, [:team_name, :webhook_url, :event_id])
    |> validate_required([:team_name, :event_id])
    |> validate_length(:team_name, max: 50)
  end
end
