defmodule Yabet.Bingo do
  @moduledoc """
  Events, teams and the participants entered into them.

  Everything here is scoped to one event. What is not -- OSRS accounts, their
  name history, their stat snapshots -- lives in `Yabet.Osrs`, because those
  outlive any single bingo and are shared across all of them.

  ## Registering

  Two phases, deliberately, so no HTTP call happens inside a database
  transaction:

      {:ok, account} = Yabet.Osrs.register_from_wom("Zezima")
      {:ok, _}       = Yabet.Bingo.register_account(participant.id, account.id)

  `Yabet.Osrs.register_from_wom/1` refuses a name WOM has never heard of, which
  is the "must be found on WOM" rule. `register_account/3` enforces the event's
  `max_accounts_per_participant`.

  ## Skeleton

  Still to come:

  TODO: `Yabet.Bingo.Board` and `Yabet.Bingo.Tile` -- the grid itself. A tile
    needs a requirement (drop name, metric threshold, or free-form), points, and
    a position on the board.
  TODO: `Yabet.Bingo.Submission` -- a screenshot URL plus the Discord message,
    channel and author it came from, the tile it claims, and a review state
    (`:pending | :approved | :rejected`) with the reviewing admin and a note.
    This is what the review page in `YabetWeb.SubmissionReviewLive` lists. It is
    also what makes the temporal tables pay off: resolve the claimed RSN through
    `Yabet.Osrs.resolve_name/3` and the submission time through
    `Yabet.Osrs.snapshot_at/2`.
  TODO: retire `Yabet.Schemas.Player`. It is superseded by `Participant` plus
    `Yabet.Osrs.Account`, and only survives until the summary workers move over.
  TODO: add Ash policies. Reads are effectively public (the Discord bot reads
    boards), writes and submission review are admin-only.
  """

  use Ash.Domain

  resources do
    resource Yabet.Bingo.Event do
      define :create_event, action: :create
      define :update_event, action: :update
      define :get_event, action: :read, get_by: [:id]
      define :list_events, action: :read
      define :list_running_events, action: :running
      define :list_active_events, action: :active

      # The bot only ever knows which Discord server a command came from, so this
      # is how an invocation finds its event. See `Yabet.Discord.EventLookup`.
      define :list_events_for_discord_guild,
        action: :for_discord_guild,
        args: [:discord_guild_id]

      define :open_registration, action: :open_registration
    end

    resource Yabet.Bingo.Team do
      define :create_team, action: :create
      define :update_team, action: :update
      define :get_team, action: :read, get_by: [:id]
      define :list_teams_for_event, action: :for_event, args: [:event_id]
    end

    resource Yabet.Bingo.Participant do
      define :create_participant, action: :create
      define :get_participant, action: :read, get_by: [:id]
      define :list_participants_for_event, action: :for_event, args: [:event_id]
      # `nil` rather than an error: the bot asks this on every command to decide
      # whether the player has registered yet.
      define :find_participant,
        action: :by_discord_user,
        args: [:event_id, :discord_user_id],
        not_found_error?: false

      define :assign_team, action: :assign_team, args: [:team_id]
      define :withdraw_participant, action: :withdraw
    end

    resource Yabet.Bingo.ParticipantAccount do
      define :list_accounts_for_participant, action: :for_participant, args: [:participant_id]
      define :list_accounts_for_event, action: :for_event, args: [:event_id]
    end
  end

  @doc """
  Registers an OSRS account for a participant.

  Enforces the event's `max_accounts_per_participant` under a lock on the
  participant row; see `Yabet.Bingo.Changes.EnforceAccountCap`.

  Returns `{:error, %Ash.Error.Invalid{}}` when the cap is met, when the account
  already plays for someone else in this event, or when the account is already
  registered to this participant.
  """
  @spec register_account(Ash.UUID.t(), Ash.UUID.t(), keyword()) ::
          {:ok, Yabet.Bingo.ParticipantAccount.t()} | {:error, term()}
  def register_account(participant_id, osrs_account_id, opts \\ []) do
    Yabet.Bingo.ParticipantAccount
    |> Ash.Changeset.for_create(
      :register,
      %{participant_id: participant_id, osrs_account_id: osrs_account_id},
      opts
    )
    |> Ash.create()
  end

  @doc """
  Registers an OSRS account for a Discord user, creating the participant if needed.

  This is `/register`. See `Yabet.Bingo.Registration` for the rules and for why
  the WOM lookup happens outside the transaction.
  """
  @spec register_participant(Yabet.Bingo.Event.t(), Yabet.Bingo.Registration.attrs(), keyword()) ::
          {:ok, map()} | {:error, Yabet.Bingo.Registration.error()}
  defdelegate register_participant(event, attrs, opts \\ []),
    to: Yabet.Bingo.Registration,
    as: :register

  @doc """
  Withdraws a Discord user from an event and releases the accounts they registered.

  This is `/unregister`.
  """
  @spec unregister_participant(Yabet.Bingo.Event.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Yabet.Bingo.Registration.error()}
  defdelegate unregister_participant(event, discord_user_id, opts \\ []),
    to: Yabet.Bingo.Registration,
    as: :unregister

  @doc """
  Folds `source_ids` into `target_id`, so one human stops being several participants.

  The legacy backfill creates a participant per OSRS account, because the old
  `players` table had no way to say two rows were the same person. This is how an
  admin puts them back together.

  Moves every registration onto the target and deletes the sources, all in one
  transaction.

  Deliberately ignores `max_accounts_per_participant`: the result should be every
  account the human actually owns, and the returned participant's
  `account_count` is there for the caller to warn on.

  ## Options

    * `:team_id` - which team the merged participant lands on. Required when the
      participants disagree, because guessing would silently move someone's
      points to another team.

  """
  @spec merge_participants(Ash.UUID.t(), [Ash.UUID.t()], keyword()) ::
          {:ok, Yabet.Bingo.Participant.t()} | {:error, term()}
  defdelegate merge_participants(target_id, source_ids, opts \\ []),
    to: Yabet.Bingo.MergeParticipants,
    as: :run
end
