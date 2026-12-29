defmodule Yabet.Bingo.RemovedTeam do
  @moduledoc """
  A team that was deleted, held on to so that it can be put back.

  Remembers who was on it, since the database clears that along with the team. One
  that has anything to show for itself is refused instead (see
  `Yabet.Bingo.Validations.NoResults`). Nothing is stored, so it lasts as long as
  whoever is holding it.
  """

  alias Yabet.Bingo
  alias Yabet.Bingo.Event
  alias Yabet.Bingo.Participant
  alias Yabet.Bingo.RosterLock
  alias Yabet.Bingo.Submission
  alias Yabet.Bingo.Team
  alias Yabet.Bingo.TeamMetricGain
  alias Yabet.Bingo.TileOverride
  alias Yabet.Schemas.Player

  import Ecto.Query, only: [from: 2]

  require Ash.Query

  @enforce_keys [:team, :member_ids]
  defstruct [:team, :member_ids]

  @type t :: %__MODULE__{team: Team.t(), member_ids: [Ash.UUID.t()]}

  @doc "Whether deleting the team would lose something that cannot be put back."
  @spec has_results?(Team.t(), keyword()) :: boolean()
  def has_results?(%{id: team_id}, opts \\ []) do
    Ash.exists?(Ash.Query.filter(Submission, team_id == ^team_id), opts) or
      Ash.exists?(Ash.Query.filter(TileOverride, team_id == ^team_id), opts) or
      Ash.exists?(Ash.Query.filter(TeamMetricGain, team_id == ^team_id and gained > 0), opts) or
      Yabet.Repo.exists?(from(player in Player, where: player.team_id == ^team_id))
  end

  @doc "Deletes the team, returning what `restore/2` needs."
  @spec remove(Team.t(), keyword()) :: {:ok, t()} | {:error, term()}
  def remove(team, opts \\ []) do
    Ash.transact([Event, Team, Participant], fn ->
      RosterLock.event(team.event_id, opts)
      RosterLock.team(team.id, opts)

      member_ids =
        Participant
        |> Ash.Query.filter(team_id == ^team.id)
        |> Ash.Query.lock(:for_update)
        |> Ash.read!(opts)
        |> Enum.map(& &1.id)

      with :ok <- Bingo.remove_team(team, opts) do
        %__MODULE__{team: team, member_ids: member_ids}
      end
    end)
  end

  @doc "Puts it back, id included. Whoever has joined another team since stays on that one."
  @spec restore(t(), keyword()) :: :ok | {:error, term()}
  def restore(%__MODULE__{team: team} = removed, opts \\ []) do
    [Event, Team, Participant]
    |> Ash.transact(fn ->
      RosterLock.event(team.event_id, opts)
      fields = Map.take(team, [:id, :team_name, :webhook_url, :event_id, :inserted_at])

      with {:ok, _team} <- Bingo.restore_team(%{fields: fields}, opts) do
        Participant
        |> Ash.Query.filter(id in ^removed.member_ids and is_nil(team_id))
        |> Ash.Query.lock(:for_update)
        |> Ash.read!(opts)
        |> Enum.reduce_while(:restored, fn participant, :restored ->
          case Bingo.assign_team(participant, team.id, opts) do
            {:ok, _participant} -> {:cont, :restored}
            {:error, reason} -> {:halt, {:error, reason}}
          end
        end)
      end
    end)
    |> case do
      {:ok, :restored} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end
end
