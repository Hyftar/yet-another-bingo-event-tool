defmodule Yabet.Bingo.Event do
  @moduledoc """
  One bingo event: a window of time, a set of teams, and the rules for who may
  enter it.

  The board it is played on is `Yabet.Bingo.Board`.
  """

  use Ash.Resource,
    otp_app: :yabet,
    domain: Yabet.Bingo,
    data_layer: AshPostgres.DataLayer,
    notifiers: [Yabet.Bingo.BoardNotifier, Yabet.Bingo.CompetitionNotifier],
    extensions: [AshCloak]

  # Turns each attribute into one with `encrypted_` in front, plus a calculation under
  # its own name that decrypts it when it is loaded.
  cloak do
    vault(Yabet.Vault)

    attributes([
      :wom_verification_code,
      :wom_group_verification_code,
      :wom_created_verification_code
    ])

    encrypt_nil?(false)
  end

  postgres do
    table "events"
    repo Yabet.Repo
  end

  # What an admin fills in, whether creating the event or changing it later.
  # `status` is deliberately not one of them: it moves through actions of its own.
  @settings [
    :name,
    :starts_at,
    :ends_at,
    :registration_closes_at,
    :prize_pool,
    :max_accounts_per_participant,
    :discord_guild_id,
    :discord_channel_id,
    :board_updates,
    :board_updates_cron,
    :board_updates_timezone,
    :wom_group_id,
    :wom_group_verification_code,
    :wom_competition_id,
    :wom_verification_code
  ]

  attributes do
    uuid_primary_key :id

    attribute :name, :string do
      allow_nil? false
      constraints max_length: 255, trim?: true, allow_empty?: false
      public? true
    end

    attribute :status, :atom do
      description """
      Where an admin last moved the event. It does not follow the clock, so an
      event that has started, or run out of time, still says `:open` here. Load
      `phase` for what the event is now.
      """

      allow_nil? false
      default :draft
      constraints one_of: [:draft, :open, :running, :finished]
      public? true
    end

    attribute :code_phrase, :string do
      allow_nil? true
      public? true
    end

    attribute :starts_at, :utc_datetime_usec, public?: true
    attribute :ends_at, :utc_datetime_usec, public?: true

    attribute :registration_closes_at, :utc_datetime_usec do
      description """
      When `/register` stops being accepted. `nil` means registration stays open
      for as long as the event's status says it is, which is the common case for
      a bingo that lets people join late.
      """

      public? true
    end

    attribute :prize_pool, :integer do
      # The most the column holds.
      constraints min: 0, max: 9_223_372_036_854_775_807

      description """
      The pot, in gp. Stored as a plain integer so it sorts and compares; it is
      `Yabet.Utils.Gp.format/1` that turns it into the "50M" the announcement
      shows. OSRS wealth fits comfortably in a 64-bit integer.
      """

      public? true
    end

    attribute :max_accounts_per_participant, :integer do
      default 1
      constraints min: 1, max: 2_147_483_647

      description """
      How many OSRS accounts one participant may register. `nil` means unlimited;
      `1` is the single-account default. Enforced by
      `Yabet.Bingo.Changes.EnforceAccountCap` on registration, and deliberately
      bypassed by an admin merge.
      """

      public? true
    end

    attribute :discord_guild_id, :string do
      constraints max_length: 32

      description "Discord snowflake of the server this event runs in. A string, because snowflakes are 64-bit."

      public? true
    end

    attribute :discord_channel_id, :string do
      constraints max_length: 32

      description """
      Where the bot announces that registration is open. A string for the same
      reason `discord_guild_id` is: snowflakes are 64-bit.
      """

      public? true
    end

    attribute :board_updates, :boolean do
      allow_nil? false
      default false

      description """
      Whether the boards are posted to `discord_channel_id` while the event is
      played. See `Yabet.Bingo.BoardUpdateSchedule`.
      """

      public? true
    end

    attribute :board_updates_cron, :string do
      constraints max_length: 100

      description """
      When the boards are posted, as `Yabet.Cron` reads it. `nil` means every 24
      hours from `starts_at`.
      """

      public? true
    end

    attribute :board_updates_timezone, :string do
      constraints max_length: 100

      description """
      The IANA zone `board_updates_cron` is written in. A name rather than an offset,
      so that 20:00 stays 20:00 when the clocks change during an event.
      """

      public? true
    end

    attribute :board_updates_since, :utc_datetime_usec do
      description "When the schedule last changed. Nothing due before that is posted."
    end

    attribute :wom_competition_id, :integer do
      # WOM's own ids are 32-bit.
      constraints min: 1, max: 2_147_483_647

      description """
      The WOM competition the board is scored from. `Yabet.BingoTools.MetricSummarizer`
      still reads this from `WOM_COMPETITION_ID`.
      """

      public? true
    end

    attribute :wom_verification_code, :string do
      constraints max_length: 100

      description """
      What WOM asks for before it changes the competition or refreshes its players.
      Encrypted, and only to be read through `Yabet.Bingo.CompetitionCode`. For a
      competition of a group this is the group's code.
      """
    end

    attribute :wom_group_id, :integer do
      constraints min: 1, max: 2_147_483_647

      description """
      The WOM group, or clan, to create the competition under. `nil` creates one that
      belongs to no group. See `Yabet.Bingo.EventCompetition`.
      """

      public? true
    end

    attribute :wom_group_verification_code, :string do
      constraints max_length: 100

      description """
      What WOM asks for before it creates something under the group. Encrypted, like
      `wom_verification_code`.
      """
    end

    attribute :wom_created_competition_id, :integer do
      description """
      The competition the app created, which stays here when an admin fills in another
      one. The app only ever changes or deletes this one.
      """
    end

    attribute :wom_created_group_id, :integer do
      description "The group that competition belongs to."
    end

    attribute :wom_created_verification_code, :string do
      constraints max_length: 100
      description "The code of that competition, out of reach of the settings form."
    end

    attribute :wom_competition_problem, :map do
      description """
      Why the competition could not be created or kept up to date the last time, as
      `Yabet.Bingo.CompetitionProblem` puts it. `nil` when it could.
      """
    end

    attribute :balance_level_weight, :integer do
      allow_nil? false
      default 5
      constraints min: 0, max: 10

      description """
      How much total level and overall experience matter when balancing teams,
      against the other weights. Zero leaves them out.
      """

      public? true
    end

    attribute :balance_combat_weight, :integer do
      allow_nil? false
      default 5
      constraints min: 0, max: 10
      description "How much combat level matters when balancing teams."
      public? true
    end

    attribute :balance_boss_weight, :integer do
      allow_nil? false
      default 5
      constraints min: 0, max: 10
      description "How much boss kills matter when balancing teams."
      public? true
    end

    attribute :balance_activity_weight, :integer do
      allow_nil? false
      default 0
      constraints min: 0, max: 10

      description """
      How much it matters on how many of the last days somebody played. Off unless asked
      for: it is a guess at how much they will play during the event.
      """

      public? true
    end

    attribute :balance_board_bosses_only, :boolean do
      allow_nil? false
      default true
      description "Whether only kills of the bosses on the board count, when it has any."
      public? true
    end

    timestamps()
  end

  relationships do
    has_many :teams, Yabet.Bingo.Team do
      destination_attribute :event_id
      public? true
    end

    has_many :participants, Yabet.Bingo.Participant do
      destination_attribute :event_id
      public? true
    end

    has_one :board, Yabet.Bingo.Board, public?: true
    has_many :submissions, Yabet.Bingo.Submission, public?: true
  end

  actions do
    defaults [:read, :destroy]

    default_accept [:status | @settings]

    create :create, primary?: true
    update :update, primary?: true

    create :plan do
      description "A new draft, from the admin form."
      accept @settings

      validate present(:starts_at), message: "is required"
      validate present(:ends_at), message: "is required"
    end

    read :running do
      description "Events being played right now."
      filter expr(in_play?)
      prepare build(sort: [starts_at: :asc])
    end

    read :active do
      description "Events that can still accept registrations or submissions."
      filter expr(phase in [:open, :running])
      prepare build(sort: [starts_at: :asc])
    end

    read :balancing_on_activity do
      description "Events yet to be played whose teams go by how active players are."
      filter expr(phase == :open and balance_activity_weight > 0)
    end

    read :awaiting_review do
      description "Events with submissions nobody has decided on, busiest first."
      filter expr(pending_submissions > 0)
      prepare build(sort: [pending_submissions: :desc])
    end

    read :needing_gains do
      description """
      Events whose metric gains are worth reading: those in play, and those that
      ended within the last day, so the last hours of a bingo are counted.
      """

      filter expr(
               in_play? or
                 (status in [:open, :running] and ended? and ends_at > ago(1, :day))
             )
    end

    read :with_board_updates do
      description """
      Events that may have a board update due: those in play, and those that ran out
      within the last two hours, which still get their last one.
      """

      filter expr(board_updates and update_window?)
    end

    read :with_team_board_updates do
      description """
      Like `:with_board_updates`, for the teams that have a channel of their own. The
      event's own setting is only about the announcement channel.
      """

      filter expr(
               update_window? and exists(teams, board_updates and not is_nil(discord_channel_id))
             )
    end

    read :with_own_competition do
      description "Events whose WOM competition the app keeps up to date."
      filter expr(own_competition? and not ended?)
    end

    read :for_discord_guild do
      description """
      The live events running in one Discord server, which is all the bot knows
      about the context a slash command arrived in.

      Returns a list rather than a single event on purpose: a server running two
      bingos at once is ambiguous, and the bot says so instead of guessing which
      one a player meant. See `Yabet.Discord.EventLookup`.
      """

      argument :discord_guild_id, :string, allow_nil?: false

      filter expr(discord_guild_id == ^arg(:discord_guild_id) and phase in [:open, :running])
      prepare build(sort: [starts_at: :asc])
    end

    update :update_settings do
      description """
      Everything on the admin form.

      Narrower than `:update` on purpose. The admin form is built from an action's
      accepted fields, and `:update` accepts `status` -- so the form that exists to
      set a channel id would also be a way to move an event between states without
      going through the actions that do that properly.
      """

      accept @settings
      require_atomic? false

      argument :remove_wom_verification_code, :boolean do
        default false
        description "Forgets the saved code. One given along with this is saved instead."
      end

      argument :remove_wom_group_verification_code, :boolean do
        default false
        description "The same for the code of the group."
      end

      validate present(:starts_at), message: "is required"
      validate present(:ends_at), message: "is required"

      change Yabet.Bingo.Changes.StampBoardUpdateSchedule

      change {Yabet.Bingo.Changes.RemoveCode, attribute: :wom_verification_code}
      change {Yabet.Bingo.Changes.RemoveCode, attribute: :wom_group_verification_code}
      change Yabet.Bingo.Changes.FollowGroupCode

      # It was about the one before.
      change atomic_update(:wom_competition_problem, nil) do
        where changing(:wom_competition_id)
      end
    end

    update :connect_competition do
      description """
      Notes the competition the app has just created. Stale when the event has been given
      one in the meantime. Only `Yabet.Bingo.EventCompetition` should use this.
      """

      accept [:wom_verification_code, :wom_created_verification_code]
      require_atomic? false
      argument :competition_id, :integer, allow_nil?: false
      argument :group_id, :integer

      change filter(expr(is_nil(wom_competition_id)))
      change set_attribute(:wom_competition_id, arg(:competition_id))
      change set_attribute(:wom_created_competition_id, arg(:competition_id))
      change set_attribute(:wom_created_group_id, arg(:group_id))
      change set_attribute(:wom_competition_problem, nil)
    end

    update :reconnect_competition do
      description "Goes back to the competition created earlier, for an event that has none."
      accept [:wom_verification_code, :wom_created_verification_code]
      require_atomic? false

      change filter(expr(is_nil(wom_competition_id) and not is_nil(wom_created_competition_id)))

      change atomic_update(:wom_competition_id, expr(wom_created_competition_id))
      change set_attribute(:wom_competition_problem, nil)
    end

    update :disconnect_competition do
      description "Forgets the created competition, once it is gone from WOM."
      accept []
      require_atomic? false

      change filter(expr(own_competition?))
      change set_attribute(:wom_competition_id, nil)
      change set_attribute(:wom_created_competition_id, nil)
      change set_attribute(:wom_created_group_id, nil)
      change set_attribute(:wom_competition_problem, nil)
      change atomic_update(:encrypted_wom_verification_code, nil)
      change atomic_update(:encrypted_wom_created_verification_code, nil)
    end

    update :note_competition_problem do
      accept [:wom_competition_problem]
    end

    update :configure_balancing do
      description "What `Yabet.Bingo.BalanceTeams` goes by."

      accept [
        :balance_level_weight,
        :balance_combat_weight,
        :balance_boss_weight,
        :balance_activity_weight,
        :balance_board_bosses_only
      ]
    end

    update :open_registration do
      description """
      Marks the event open and announces it in its Discord channel.

      The announcement is enqueued rather than sent inline: posting to Discord is
      a network call, and an event that opened but failed to announce should be
      retried, not rolled back.

      Only a draft can be opened, going by the database: a page left open since then
      would otherwise bring a finished event back.
      """

      accept []
      require_atomic? false

      validate compare(:ends_at, greater_than: &DateTime.utc_now/0) do
        where present(:ends_at)
        message "has already passed"
      end

      change filter(expr(status == :draft))
      change set_attribute(:status, :open)
      change {Yabet.Bingo.Changes.AnnounceRegistration, []}
    end

    update :finish do
      description """
      Ends an event being played, whatever its end date says.

      The filter is part of the update itself, so an event that ended or was
      finished by someone else in the meantime comes back as a stale record.
      """

      accept []
      require_atomic? false

      change filter(expr(in_play?))
      change set_attribute(:status, :finished)
      change {Yabet.Bingo.Changes.SyncFinalGains, []}
    end

    update :reopen do
      description """
      Takes back `:finish`, as long as there is time left. One whose end date has
      gone by needs a later one first: opened as it is, it would still be over, but
      `:needing_gains` would go on adding to the gains `:finish` settled.
      """

      accept []
      require_atomic? false

      change filter(expr(status == :finished and (is_nil(ends_at) or ends_at > now())))
      change set_attribute(:status, :open)
    end

    update :return_to_draft do
      description """
      Takes back `:open_registration`, until the event starts. Whoever registered
      stays registered, and an announcement already posted stays on Discord.
      """

      accept []
      require_atomic? false

      change filter(expr(phase == :open))
      change set_attribute(:status, :draft)
    end
  end

  aggregates do
    count :pending_submissions, :submissions do
      filter expr(status == :pending)
      description "How many submissions are waiting on an admin."
    end

    count :team_count, :teams do
      description "How many teams are competing, for the admin pages."
    end

    count :participant_count, :participants do
      # Withdrawn participants keep their row so their team and, later, their
      # submissions survive; they are not playing, so they do not count.
      filter expr(status == :active)
      description "How many players are actually entered."
    end
  end

  calculations do
    calculate :ended?,
              :boolean,
              expr(status == :finished or (not is_nil(ends_at) and ends_at <= now())),
              description: "Whether it is over, by an admin's hand or by its end date."

    calculate :phase,
              :atom,
              expr(
                cond do
                  ended? -> :finished
                  in_play? -> :running
                  true -> status
                end
              ),
              constraints: [one_of: [:draft, :open, :running, :finished]],
              description: """
              What the event is now: its status, moved along by its dates. An open
              event is running from its start date, and anything past its end date
              is finished. A draft stays one until registration is opened.
              """

    calculate :in_play?,
              :boolean,
              expr(
                not ended? and
                  (status == :running or (status == :open and starts_at <= now()))
              ),
              description: """
              Whether drops count yet. An event whose start date has passed is in
              play, though its status still says `:open`.
              """

    calculate :update_window?,
              :boolean,
              expr(
                status in [:open, :running] and starts_at <= now() and
                  (is_nil(ends_at) or ends_at > ago(2, :hour))
              ),
              description: "Whether a board update can be due, the last one included."

    calculate :wom_verification_code_saved?,
              :boolean,
              expr(not is_nil(encrypted_wom_verification_code)),
              description: "All that the admin pages say about the code."

    calculate :wom_group_verification_code_saved?,
              :boolean,
              expr(not is_nil(encrypted_wom_group_verification_code)),
              description: "All that the admin pages say about the code of the group."

    calculate :own_competition?,
              :boolean,
              expr(
                not is_nil(wom_competition_id) and
                  wom_competition_id == wom_created_competition_id
              ),
              description: "Whether the competition it uses is one the app created."

    calculate :registration_open?,
              :boolean,
              expr(
                status == :open and not ended? and
                  (is_nil(registration_closes_at) or registration_closes_at > now())
              ),
              description: "Whether `/register` should still be accepted for this event."
  end

  validations do
    validate {Yabet.Bingo.Validations.Snowflake, attribute: :discord_guild_id}
    validate {Yabet.Bingo.Validations.Snowflake, attribute: :discord_channel_id}
    validate Yabet.Bingo.Validations.BoardUpdateSchedule

    validate present(:board_updates_timezone) do
      where present(:board_updates_cron)
      message "is required"
    end

    validate compare(:ends_at, greater_than: :starts_at) do
      where [present(:starts_at), present(:ends_at)]
      message "must be after the start"
    end

    validate compare(:registration_closes_at, less_than_or_equal_to: :ends_at) do
      where [present(:registration_closes_at), present(:ends_at)]
      message "must not be after the event ends"
    end
  end
end
