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

  ## Boards

  An event has one `Board` of `Tile`s, and each tile a tree of `Requirement`s.
  `Yabet.Bingo.Scoreboard` works out where every team stands on it, from three
  things: approved `Submission`s, the `TeamMetricGain`s synced from Wise Old Man,
  and any `TileOverride` an admin has put in place.

  ## Teams

  `Yabet.Bingo.Roster` says who is on which team and how the teams compare, going
  by the stats of the accounts registered. `Yabet.Bingo.BalanceTeams` fills the
  teams from that, and `Yabet.Bingo.RemovedTeam` deletes one and puts it back.
  `Yabet.Bingo.TeamChannel` gives a team a channel of its own on Discord, and
  `Yabet.Bingo.EventCompetition` has the teams compete on Wise Old Man.

  ## Skeleton

  Still to come:

  TODO: retire `Yabet.Schemas.Player`. It is superseded by `Participant` plus
    `Yabet.Osrs.Account`, and only survives until the summary workers move over.
  TODO: add Ash policies. Reads are effectively public (the Discord bot reads
    boards), writes and submission review are admin-only.
  """

  use Ash.Domain

  require Ash.Query

  resources do
    resource Yabet.Bingo.Event do
      define :create_event, action: :create
      define :plan_event, action: :plan
      define :update_event, action: :update
      define :get_event, action: :read, get_by: [:id]
      define :list_events, action: :read
      define :list_running_events, action: :running
      define :list_active_events, action: :active
      define :list_events_needing_gains, action: :needing_gains
      define :list_events_balancing_on_activity, action: :balancing_on_activity
      define :list_events_with_board_updates, action: :with_board_updates
      define :list_events_with_team_board_updates, action: :with_team_board_updates
      define :list_events_awaiting_review, action: :awaiting_review

      # The bot only ever knows which Discord server a command came from, so this
      # is how an invocation finds its event. See `Yabet.Discord.EventLookup`.
      define :list_events_for_discord_guild,
        action: :for_discord_guild,
        args: [:discord_guild_id]

      define :list_events_with_own_competition, action: :with_own_competition

      define :connect_competition,
        action: :connect_competition,
        args: [:competition_id, :group_id]

      define :reconnect_competition, action: :reconnect_competition
      define :disconnect_competition, action: :disconnect_competition

      define :note_competition_problem,
        action: :note_competition_problem,
        args: [:wom_competition_problem]

      define :configure_balancing, action: :configure_balancing
      define :open_registration, action: :open_registration
      define :finish_event, action: :finish
      define :reopen_event, action: :reopen
      define :return_event_to_draft, action: :return_to_draft
    end

    resource Yabet.Bingo.Team do
      define :create_team, action: :create
      define :update_team, action: :update
      define :rename_team, action: :rename, args: [:team_name]
      define :configure_team, action: :configure
      define :connect_team_channel, action: :connect_channel, args: [:channel_id]
      define :reconnect_team_channel, action: :reconnect_channel, args: [:channel_id]
      define :disconnect_team_channel, action: :disconnect_channel
      define :note_team_welcome, action: :note_welcome, args: [:discord_welcome_message_id]
      define :remove_team, action: :remove
      define :restore_team, action: :restore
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

    resource Yabet.Bingo.PastRegistration

    resource Yabet.Bingo.Board do
      define :create_board, action: :create
      define :resize_board, action: :resize, args: [:size]

      define :board_for_event,
        action: :for_event,
        args: [:event_id],
        not_found_error?: false
    end

    resource Yabet.Bingo.Tile do
      define :get_tile, action: :read, get_by: [:id]
      define :update_tile, action: :update
      define :set_tile_image, action: :set_image, args: [:image_item_id]
    end

    resource Yabet.Bingo.Requirement do
      define :get_requirement, action: :read, get_by: [:id]
      define :add_group, action: :add_group
      define :add_item_goal, action: :add_item
      define :add_metric_goal, action: :add_metric
      define :configure_requirement, action: :configure
      define :remove_requirement, action: :remove
    end

    resource Yabet.Bingo.TileOverride do
      define :force_complete_tile, action: :create, args: [:tile_id, :team_id]
    end

    resource Yabet.Bingo.TeamMetricGain do
      define :record_metric_gain, action: :record
    end

    resource Yabet.Bingo.Submission do
      define :submit, action: :submit
      define :get_submission, action: :read, get_by: [:id]
      define :list_submissions, action: :queue
      define :approve_submission, action: :approve
      define :unapprove_submission, action: :unapprove
      define :reject_submission, action: :reject
      define :reattribute_submission, action: :reattribute, args: [:participant_id]
    end

    resource Yabet.Bingo.SubmissionScreenshot do
      define :get_screenshot, action: :for_submission, args: [:submission_id]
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

  @doc "Puts a goal or group at `index` inside `parent_id`. See `Yabet.Bingo.MoveRequirement`."
  @spec move_requirement(Ash.UUID.t(), Ash.UUID.t(), non_neg_integer(), keyword()) ::
          :ok | {:error, term()}
  defdelegate move_requirement(id, parent_id, index, opts \\ []),
    to: Yabet.Bingo.MoveRequirement,
    as: :run

  @doc "Lifts a forced completion, leaving the tile to what its goals say."
  @spec undo_force_complete(Ash.UUID.t(), integer(), keyword()) :: :ok
  def undo_force_complete(tile_id, team_id, opts \\ []) do
    Yabet.Bingo.TileOverride
    |> Ash.Query.filter(tile_id == ^tile_id and team_id == ^team_id)
    |> Ash.bulk_destroy!(:destroy, %{}, [notify?: true] ++ opts)

    :ok
  end

  @doc """
  Submissions to compare `submission` with before approving it.

  `team_id` and `requirement_id` are what it is about to be approved for, which
  need not be saved on it yet.
  """
  @spec possible_duplicates(
          Yabet.Bingo.Submission.t(),
          integer() | nil,
          Ash.UUID.t() | nil,
          keyword()
        ) :: [Yabet.Bingo.Submission.t()]
  def possible_duplicates(submission, team_id, requirement_id, opts \\ []) do
    Yabet.Bingo.Submission
    |> Ash.Query.for_read(:possible_duplicates, %{
      id: submission.id,
      event_id: submission.event_id,
      screenshot_sha256: submission.screenshot_sha256,
      team_id: team_id,
      requirement_id: requirement_id
    })
    |> Ash.read!(opts)
  end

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
