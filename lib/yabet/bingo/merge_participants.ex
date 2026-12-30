defmodule Yabet.Bingo.MergeParticipants do
  @moduledoc """
  Folds several participants into one.

  The legacy backfill creates a participant per OSRS account, because the old
  `players` table recorded a username and nothing else -- there was no way to say
  two rows belonged to the same person. So after backfilling, one human with a
  main and two alts is three participants. This is how an admin says "these are
  all me".

  Everything happens in one transaction, and the order matters: registrations
  move off the sources before the sources are deleted, because
  `participant_accounts` cascades on delete and would take them with it.

  Submissions move too. They keep the team they were made for, so merging never
  changes a score.

  Both participant rows are locked `FOR UPDATE` first, so a registration arriving
  mid-merge waits rather than attaching to a participant that is about to vanish.

  ## What it refuses to guess

  If the participants sit on different teams, merging has to pick one, and
  picking wrong silently moves someone's points to another team. So it errors
  unless the caller names the team explicitly. The one thing it will work out for
  itself is a target with no team at all, which adopts the team its sources agree
  on.

  ## What it deliberately ignores

  `Yabet.Bingo.Event.max_accounts_per_participant`. The cap exists to stop a
  player registering more accounts than the event allows; it has nothing useful
  to say about an admin correcting the record. The merged participant's
  `account_count` comes back loaded so the caller can warn if the result now
  exceeds it.
  """

  alias Yabet.Bingo.Participant
  alias Yabet.Bingo.ParticipantAccount
  alias Yabet.Bingo.Submission
  alias Yabet.Bingo.TeamChannel

  require Ash.Query

  @type error ::
          :target_not_found
          | {:not_found, [Ash.UUID.t()]}
          | {:different_events, [Ash.UUID.t()]}
          | {:ambiguous_team, [integer()]}

  @doc """
  Merges `source_ids` into `target_id`.

  Returns the target participant with `:account_count` and `:participant_accounts`
  loaded. A source id equal to the target, or repeated, is ignored rather than
  treated as an error -- callers building the list from a UI selection should not
  have to de-duplicate first.

  ## Options

    * `:team_id` - the team the merged participant ends on. Required when the
      participants disagree about it.

  """
  @spec run(Ash.UUID.t(), [Ash.UUID.t()], keyword()) ::
          {:ok, Ash.Resource.record()} | {:error, error() | term()}
  def run(target_id, source_ids, opts \\ []) do
    {team_id, opts} = Keyword.pop(opts, :team_id)

    source_ids = source_ids |> List.wrap() |> Enum.uniq() |> Enum.reject(&(&1 == target_id))

    # The checks below all run before anything is written, so a rejection needs no
    # rollback -- and returning it as a value rather than an error keeps the
    # reason a plain term. `Ash.transact/3` would otherwise wrap it in an
    # `Ash.Error`, which is right for a database failure and useless for
    # "you have to tell me which team".
    Participant
    |> Ash.transact(
      fn ->
        with {:ok, target} <- lock_target(target_id, opts),
             {:ok, sources} <- lock_sources(source_ids, target, opts),
             {:ok, team_id} <- resolve_team(target, sources, team_id) do
          {:merged, do_merge(target, sources, team_id, opts)}
        else
          {:error, reason} -> {:rejected, reason}
        end
      end,
      opts
    )
    |> case do
      {:ok, {:merged, participant}} -> {:ok, participant}
      {:ok, {:rejected, reason}} -> {:error, reason}
      {:error, reason} -> {:error, reason}
    end
  end

  defp lock_target(target_id, opts) do
    Participant
    |> Ash.Query.filter(id == ^target_id)
    |> Ash.Query.lock(:for_update)
    |> Ash.read_one!(opts)
    |> case do
      nil -> {:error, :target_not_found}
      target -> {:ok, target}
    end
  end

  defp lock_sources([], _target, _opts), do: {:ok, []}

  defp lock_sources(source_ids, target, opts) do
    sources =
      Participant
      |> Ash.Query.filter(id in ^source_ids)
      |> Ash.Query.lock(:for_update)
      |> Ash.read!(opts)

    missing = source_ids -- Enum.map(sources, & &1.id)
    cross_event = Enum.reject(sources, &(&1.event_id == target.event_id))

    cond do
      missing != [] ->
        {:error, {:not_found, missing}}

      # Merging across events would move an account into an event it never
      # registered for, and the composite foreign key would reject it anyway.
      cross_event != [] ->
        {:error, {:different_events, Enum.map(cross_event, & &1.id)}}

      true ->
        {:ok, sources}
    end
  end

  defp resolve_team(_target, _sources, team_id) when not is_nil(team_id), do: {:ok, team_id}

  defp resolve_team(target, sources, nil) do
    case [target | sources] |> Enum.map(& &1.team_id) |> Enum.reject(&is_nil/1) |> Enum.uniq() do
      [] -> {:ok, nil}
      [only] -> {:ok, only}
      several -> {:error, {:ambiguous_team, several}}
    end
  end

  defp do_merge(target, sources, team_id, opts) do
    # No de-duplication needed. Everything here is in one event, and
    # `participant_accounts` has a unique index on (event_id, osrs_account_id) --
    # so no two of these participants can be holding the same account to begin
    # with. If that index were ever dropped, the `:adopt` create below fails loudly
    # on the constraint rather than merging something incoherent.
    sources
    |> Enum.flat_map(&registrations(&1.id, opts))
    |> Enum.each(&adopt(&1, target, opts))

    sources
    |> Enum.flat_map(&submissions(&1.id, opts))
    |> Enum.each(&Yabet.Bingo.reattribute_submission!(&1, target.id, opts))

    # The other Discord accounts have no business in a team's channel anymore.
    for source <- sources do
      teams = TeamChannel.lock([source.team_id])
      Ash.destroy!(source, opts)
      TeamChannel.sync_member(teams, source)
    end

    target
    |> Ash.Changeset.for_update(:assign_team, %{team_id: team_id}, opts)
    |> Ash.update!()
    |> Ash.load!([:account_count, :participant_accounts], opts)
  end

  # Moved by create-then-destroy rather than an update, so `:adopt` derives
  # `event_id` the same way registration does and the composite foreign key stays
  # satisfied at every point. The destroy comes second because the unique index
  # would otherwise see both rows at once.
  defp adopt(registration, target, opts) do
    Ash.destroy!(registration, opts)

    ParticipantAccount
    |> Ash.Changeset.for_create(
      :adopt,
      %{
        participant_id: target.id,
        osrs_account_id: registration.osrs_account_id,
        registered_at: registration.registered_at
      },
      opts
    )
    |> Ash.create!()
  end

  defp submissions(participant_id, opts) do
    Submission
    |> Ash.Query.filter(participant_id == ^participant_id)
    |> Ash.read!(opts)
  end

  defp registrations(participant_id, opts) do
    ParticipantAccount
    |> Ash.Query.filter(participant_id == ^participant_id)
    |> Ash.Query.sort(registered_at: :asc)
    |> Ash.read!(opts)
  end
end
