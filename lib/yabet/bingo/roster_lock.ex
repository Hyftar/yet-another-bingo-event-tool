defmodule Yabet.Bingo.RosterLock do
  @moduledoc """
  Keeps changes to the same teams from running into each other.

  Whatever rearranges a whole event takes `event/2` first, so that those happen one
  after another. Deleting a team also takes `team/2`: it waits for whoever is still
  adding something to that team, which the checks before the deletion then see.

  Both only make sense inside a transaction.
  """

  alias Yabet.Bingo.Event
  alias Yabet.Bingo.Team

  require Ash.Query

  @doc "Not a full `FOR UPDATE`, which would hold up everybody registering."
  @spec event(Ash.UUID.t(), keyword()) :: Event.t() | nil
  def event(id, opts) do
    Event
    |> Ash.Query.filter(id == ^id)
    |> Ash.Query.lock("FOR NO KEY UPDATE")
    |> Ash.read_one!(opts)
  end

  @spec team(integer(), keyword()) :: Team.t() | nil
  def team(id, opts) do
    Team
    |> Ash.Query.filter(id == ^id)
    |> Ash.Query.lock(:for_update)
    |> Ash.read_one!(opts)
  end
end
