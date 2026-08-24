defmodule Yabet.Osrs.Backfill do
  @moduledoc """
  Links the participants created by `BackfillLegacyEvent` to real OSRS accounts.

  The migration could get as far as creating one participant per row of the old
  `players` table, but no further: an account needs its WOM player id, and that
  means an HTTP request per player. Migrations must not make network calls, so
  the rest happens here, after the deploy.

  ## Pairing participants back up with usernames

  The migration inserted participants in whatever order Postgres returned the
  `players` rows, keeping only the team. Nothing on a participant records which
  username it came from -- there was nowhere to put it, since the whole point of
  the new model is that names live on accounts.

  So this re-derives the pairing the same way: walk `players` and the
  account-less participants of the legacy event in a stable order, matched on
  team. Within a team the assignment is arbitrary, and that is fine -- the
  participants are interchangeable until they have an account, they carry no
  Discord identity, and any of them is an equally correct home for the account.

  ## Idempotent and resumable

  A participant that already has an account is skipped, so a run interrupted
  half-way through by a WOM outage or a rate limit picks up where it left off.
  That matters: 46 accounts at WOM's un-keyed limit of 20 requests a minute is
  more than two minutes of requests, and any of them can fail.

  Usernames WOM cannot resolve are reported and left unlinked, for an admin to
  sort out by hand. That is not a failure of the run.

  ## Running it

      # dev
      direnv exec . mix yabet.backfill_accounts

      # production, inside the release
      bin/yabet rpc 'Yabet.Osrs.Backfill.run()'

  """

  alias Yabet.Bingo.Participant
  alias Yabet.Bingo.ParticipantAccount
  alias Yabet.Osrs
  alias Yabet.Osrs.Username
  alias Yabet.Repo

  require Ash.Query
  require Logger

  # Matches the id `BackfillLegacyEvent` hard-codes.
  @legacy_event_id "a0000000-0000-4000-8000-000000000001"

  @type result :: %{
          linked: non_neg_integer(),
          skipped: non_neg_integer(),
          failed: [{String.t(), term()}]
        }

  @doc """
  Resolves every legacy username against WOM and attaches it to a participant.

  Returns a tally. `:failed` holds `{username, reason}` pairs, most usefully
  `{username, :not_on_hiscores}` for a name that no longer exists.
  """
  @spec run(keyword()) :: {:ok, result()} | {:error, term()}
  def run(opts \\ []) do
    event_id = Keyword.get(opts, :event_id, @legacy_event_id)

    case pairings(event_id) do
      [] ->
        Logger.info("Osrs.Backfill: nothing left to link")
        {:ok, %{linked: 0, skipped: 0, failed: []}}

      pairings ->
        Logger.info("Osrs.Backfill: linking #{length(pairings)} legacy player(s)")
        {:ok, Enum.reduce(pairings, %{linked: 0, skipped: 0, failed: []}, &link/2)}
    end
  end

  defp link({username, participant}, tally) do
    case Osrs.register_from_wom(username) do
      {:ok, account} ->
        attach(username, participant, account, tally)

      {:error, reason} ->
        Logger.warning(
          "Osrs.Backfill: could not resolve #{inspect(username)}: #{inspect(reason)}"
        )

        Map.update!(tally, :failed, &[{username, reason} | &1])
    end
  end

  defp attach(username, participant, account, tally) do
    case Yabet.Bingo.register_account(participant.id, account.id) do
      {:ok, _registration} ->
        Map.update!(tally, :linked, &(&1 + 1))

      # Already registered, most likely because a previous run got this far
      # before failing. Not an error.
      {:error, %Ash.Error.Invalid{}} = error ->
        Logger.info(
          "Osrs.Backfill: #{username} already registered or rejected: #{inspect(error)}"
        )

        Map.update!(tally, :skipped, &(&1 + 1))

      {:error, reason} ->
        Map.update!(tally, :failed, &[{username, reason} | &1])
    end
  end

  # Legacy usernames zipped against the participants still missing an account,
  # grouped by team so a player keeps the team they were on.
  #
  # Both sides have to be filtered, not just the participants. Dropping only the
  # linked participants and zipping against the full username list re-pairs the
  # first usernames of each team -- ones already linked -- and never reaches the
  # ones that still need doing. So linked usernames come out too, which is what
  # makes a resumed run pick up where it actually left off.
  defp pairings(event_id) do
    linked = registered_usernames(event_id)

    usernames_by_team =
      legacy_usernames_by_team()
      |> Map.new(fn {team_id, usernames} ->
        {team_id, Enum.reject(usernames, &MapSet.member?(linked, Username.normalize(&1)))}
      end)

    participants_by_team = unlinked_participants_by_team(event_id)

    participants_by_team
    |> Map.keys()
    |> Enum.flat_map(fn team_id ->
      usernames_by_team
      |> Map.get(team_id, [])
      |> Enum.zip(Map.get(participants_by_team, team_id, []))
    end)
  end

  # Normalized usernames of accounts already registered for this event. Matching
  # on the normalized form is what makes "B r a n n" and "b r a n n" the same
  # player.
  defp registered_usernames(event_id) do
    ParticipantAccount
    |> Ash.Query.filter(event_id == ^event_id)
    |> Ash.Query.load(:account)
    |> Ash.read!()
    |> MapSet.new(& &1.account.username)
  end

  # Raw SQL because `Yabet.Schemas.Player` is on its way out and this is the last
  # thing that needs to read it.
  defp legacy_usernames_by_team do
    %Postgrex.Result{rows: rows} =
      Repo.query!("SELECT team_id, username FROM players ORDER BY team_id NULLS FIRST, id")

    rows
    |> Enum.group_by(fn [team_id, _username] -> team_id end, fn [_team_id, username] ->
      username
    end)
  end

  defp unlinked_participants_by_team(event_id) do
    Participant
    |> Ash.Query.filter(event_id == ^event_id)
    |> Ash.Query.load(:account_count)
    |> Ash.Query.sort(inserted_at: :asc, id: :asc)
    |> Ash.read!()
    |> Enum.filter(&(&1.account_count == 0))
    |> Enum.group_by(& &1.team_id)
  end
end
