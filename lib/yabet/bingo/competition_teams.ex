defmodule Yabet.Bingo.CompetitionTeams do
  @moduledoc """
  The teams of an event, as Wise Old Man is to have them in its competition.

  A team there needs at least one account, and nobody can take part without a team. So
  empty teams and players without a team are left out until that changes.

  Names there are short and have to differ, which ours do not, so some get cut off or
  numbered.
  """

  alias Yabet.Bingo.ParticipantAccount
  alias Yabet.WOM.Label

  require Ash.Query

  @name_limit 30

  @type t :: %{name: String.t(), registrations: [ParticipantAccount.t()]}

  @doc "The registrations have their account and participant loaded."
  @spec list(Ash.UUID.t(), keyword()) :: [t()]
  def list(event_id, opts \\ []) do
    registrations = registrations_by_team(event_id, opts)

    event_id
    |> Yabet.Bingo.list_teams_for_event!(opts)
    |> Enum.sort_by(& &1.id)
    |> Enum.filter(&is_map_key(registrations, &1.id))
    |> Enum.map_reduce(MapSet.new(), fn team, taken ->
      name = available(team.team_name, taken)

      {%{name: name, registrations: registrations[team.id]},
       MapSet.put(taken, String.downcase(name))}
    end)
    |> elem(0)
  end

  defp registrations_by_team(event_id, opts) do
    ParticipantAccount
    |> Ash.Query.filter(
      event_id == ^event_id and participant.status == :active and
        not is_nil(participant.team_id)
    )
    |> Ash.Query.sort(registered_at: :asc, id: :asc)
    |> Ash.Query.load([:account, :participant])
    |> Ash.read!(opts)
    |> Enum.group_by(& &1.participant.team_id)
  end

  defp available(name, taken) do
    1
    |> Stream.iterate(&(&1 + 1))
    |> Stream.map(&numbered(name, &1))
    |> Enum.find(&(String.downcase(&1) not in taken))
  end

  defp numbered(name, 1), do: Label.fit(name, @name_limit)

  defp numbered(name, number) do
    suffix = " (#{number})"
    Label.fit(name, @name_limit - String.length(suffix)) <> suffix
  end
end
