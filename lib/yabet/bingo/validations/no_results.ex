defmodule Yabet.Bingo.Validations.NoResults do
  @moduledoc """
  Refuses to delete a team that has submissions, tiles completed by hand or gains,
  or that the daily summary still reports on: none of those could be put back.
  """

  use Ash.Resource.Validation

  alias Yabet.Bingo.RemovedTeam

  @impl Ash.Resource.Validation
  def validate(changeset, _opts, context) do
    if RemovedTeam.has_results?(changeset.data, Ash.Context.to_opts(context)) do
      {:error, field: :id, message: "already has results"}
    else
      :ok
    end
  end
end
