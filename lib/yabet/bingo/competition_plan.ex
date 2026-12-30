defmodule Yabet.Bingo.CompetitionPlan do
  @moduledoc """
  What the Wise Old Man competition of an event should look like, and how that differs
  from what it looks like now.

  Players are recognised by their WOM id, and one who is in the competition already goes
  by the name it has there. Ours may be behind on a rename, and sending the old name
  would take the player out and put a stranger in.

  The id of a player can change too: WOM merges two profiles when a rename is reported
  late, and archives or deletes the newer one. `unrecognised/2` finds those.
  """

  alias Yabet.Bingo.BoardMetrics
  alias Yabet.Bingo.CompetitionTeams
  alias Yabet.WOM.Label

  @title_limit 50

  # WOM wants at least one metric, and this one gives nothing away.
  @default_metrics ["overall"]

  # Far enough ahead for the request to arrive before it.
  @soonest_seconds 60

  @enforce_keys [:title, :starts_at, :ends_at, :metrics, :teams]
  defstruct [:title, :starts_at, :ends_at, :metrics, :teams]

  @type t :: %__MODULE__{
          title: String.t(),
          starts_at: DateTime.t(),
          ends_at: DateTime.t(),
          metrics: [String.t()],
          teams: [CompetitionTeams.t()]
        }

  @doc "The event has to have its `phase` loaded, and both of its dates set."
  @spec build(Yabet.Bingo.Event.t(), keyword()) :: t()
  def build(event, opts \\ []) do
    %__MODULE__{
      title: Label.fit(event.name, @title_limit),
      # As precise as WOM is, or they would never be the same.
      starts_at: DateTime.truncate(event.starts_at, :millisecond),
      ends_at: DateTime.truncate(event.ends_at, :millisecond),
      metrics: metrics(event, opts),
      teams: CompetitionTeams.list(event.id, opts)
    }
  end

  @doc """
  The fields to create it with, unless it would be over before it started or have nobody in
  it. Without teams, WOM would enter the whole clan instead.

  WOM does not create one that has started. For an event that has, it is made to start in
  a moment, and `changes/2` then moves that back to when it really did.
  """
  @spec creation(t(), DateTime.t()) :: {:ok, map()} | {:error, :over | :no_players}
  def creation(plan, now \\ DateTime.utc_now()) do
    soonest = now |> DateTime.add(@soonest_seconds) |> DateTime.truncate(:millisecond)
    starts_at = Enum.max([plan.starts_at, soonest], DateTime)

    teams = plan |> placed(%{}) |> teams()

    cond do
      not DateTime.before?(starts_at, plan.ends_at) ->
        {:error, :over}

      teams == [] ->
        {:error, :no_players}

      true ->
        {:ok,
         %{
           title: plan.title,
           metrics: plan.metrics,
           startsAt: DateTime.to_iso8601(starts_at),
           endsAt: DateTime.to_iso8601(plan.ends_at),
           teams: teams
         }}
    end
  end

  @doc "The fields that differ from `details`, a competition as WOM describes it."
  @spec changes(t(), map()) :: map()
  def changes(plan, details) do
    placed = placed(plan, names(details))

    %{}
    |> put_unless(details["title"] == plan.title, :title, plan.title)
    |> put_unless(same_time?(details["startsAt"], plan.starts_at), :startsAt, plan.starts_at)
    |> put_unless(same_time?(details["endsAt"], plan.ends_at), :endsAt, plan.ends_at)
    |> put_unless(current_metrics(details) == plan.metrics, :metrics, plan.metrics)
    |> put_unless(
      current_teams(details) == Map.new(placed, &{&1.id, &1.team}),
      :teams,
      teams(placed)
    )
  end

  @doc """
  The registrations whose account is not in the competition, going by its WOM id. Once the
  teams have been sent, that means WOM knows the player by another name or profile than we
  do, and that gains there are not counted for them.
  """
  @spec unrecognised(t(), map()) :: [Yabet.Bingo.ParticipantAccount.t()]
  def unrecognised(plan, details) do
    present = names(details)

    for %{registrations: registrations} <- plan.teams,
        registration <- registrations,
        not is_map_key(present, registration.account.wom_player_id),
        do: registration
  end

  # The competition is public, and what is on the board is not until the event starts.
  defp metrics(%{phase: :running} = event, opts) do
    case BoardMetrics.list(event.id, opts) do
      [] -> @default_metrics
      metrics -> metrics
    end
  end

  defp metrics(_event, _opts), do: @default_metrics

  # Who can be sent, as `:id`, `:name` and `:team`, given the names of who is in there by
  # their ids. Left out are archived profiles, whose name is not the player's, and accounts
  # with the same name as another: one of those was renamed without us knowing yet, and WOM
  # would refuse all of the teams over it.
  defp placed(plan, names) do
    accounts =
      for %{name: team, registrations: registrations} <- plan.teams,
          %{account: account} <- registrations,
          do: {team, account}

    {known, new} = Enum.split_with(accounts, fn {_team, %{wom_player_id: id}} -> names[id] end)

    known = for {team, %{wom_player_id: id}} <- known, do: %{id: id, name: names[id], team: team}
    taken = MapSet.new(known, &standardise(&1.name))
    ids = Map.new(names, fn {id, name} -> {standardise(name), id} end)

    new =
      for {team, account} <- new,
          account.wom_status != :archived,
          name = standardise(account.username),
          name not in taken,
          do: %{id: ids[name] || account.wom_player_id, name: name, team: team}

    known ++ Enum.uniq_by(new, & &1.name)
  end

  defp teams(placed) do
    placed
    |> Enum.group_by(& &1.team, & &1.name)
    |> Enum.map(fn {team, names} -> %{name: team, participants: names} end)
  end

  # How WOM writes a username when it compares two of them.
  defp standardise(username) do
    username |> String.replace(~r/[-_\s]/u, " ") |> String.trim() |> String.downcase()
  end

  defp current_teams(details) do
    Map.new(details["participations"], &{&1["player"]["id"], &1["teamName"]})
  end

  defp current_metrics(details), do: details["metrics"] |> Enum.map(& &1["metric"]) |> Enum.sort()

  defp names(details) do
    Map.new(details["participations"], &{&1["player"]["id"], &1["player"]["username"]})
  end

  defp same_time?(text, time) do
    case DateTime.from_iso8601(text) do
      {:ok, current, _offset} -> DateTime.compare(current, time) == :eq
      _unreadable -> false
    end
  end

  defp put_unless(changes, true, _key, _value), do: changes

  defp put_unless(changes, false, key, %DateTime{} = value),
    do: Map.put(changes, key, DateTime.to_iso8601(value))

  defp put_unless(changes, false, key, value), do: Map.put(changes, key, value)
end
