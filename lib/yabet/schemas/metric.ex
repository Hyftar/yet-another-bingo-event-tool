defmodule Yabet.Schemas.Metric do
  @moduledoc """
  A tracked metric and the target a player or team must reach for it.
  """

  use Ecto.Schema

  import Ecto.Changeset

  @type t :: %__MODULE__{}

  schema "metrics" do
    field(:metric_name, :string)
    field(:target, :integer)
  end

  @doc false
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(metric, attrs) do
    metric
    |> cast(attrs, [:metric_name, :target])
    |> validate_required([:metric_name, :target])
    |> validate_length(:metric_name, max: 25)
  end
end
