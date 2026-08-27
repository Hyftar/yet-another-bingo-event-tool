defmodule Yabet.Bingo.Event do
  @moduledoc """
  One bingo event: a window of time, a set of teams, and the rules for who may
  enter it.

  Only the fields participants need are here. The board and its tiles are a
  separate slice; see the TODOs in `Yabet.Bingo`.
  """

  use Ash.Resource,
    otp_app: :yabet,
    domain: Yabet.Bingo,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "events"
    repo Yabet.Repo
  end

  attributes do
    uuid_primary_key :id

    attribute :name, :string do
      allow_nil? false
      constraints max_length: 255, trim?: true, allow_empty?: false
      public? true
    end

    attribute :status, :atom do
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
      constraints min: 0

      description """
      The pot, in gp. Stored as a plain integer so it sorts and compares; it is
      `Yabet.Utils.Gp.format/1` that turns it into the "50M" the announcement
      shows. OSRS wealth fits comfortably in a 64-bit integer.
      """

      public? true
    end

    attribute :max_accounts_per_participant, :integer do
      default 1
      constraints min: 1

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

    attribute :wom_competition_id, :integer do
      description """
      The WOM competition the board is scored from. `Yabet.BingoTools.MetricSummarizer`
      still reads this from `WOM_COMPETITION_ID`.

      TODO: the matching verification code is also still an env var. Per-event
      codes are secrets and need encryption at rest (`ash_cloak`) before they can
      live in this table.
      """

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
  end

  actions do
    defaults [:read, :destroy]

    default_accept [
      :name,
      :status,
      :starts_at,
      :ends_at,
      :registration_closes_at,
      :prize_pool,
      :max_accounts_per_participant,
      :discord_guild_id,
      :discord_channel_id,
      :wom_competition_id
    ]

    create :create, primary?: true
    update :update, primary?: true

    read :running do
      filter expr(status == :running)
      prepare build(sort: [starts_at: :asc])
    end

    read :active do
      description "Events that can still accept registrations or submissions."
      filter expr(status in [:open, :running])
      prepare build(sort: [starts_at: :asc])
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

      filter expr(discord_guild_id == ^arg(:discord_guild_id) and status in [:open, :running])
      prepare build(sort: [starts_at: :asc])
    end

    update :update_discord_settings do
      description """
      The fields the bot reads, and nothing else.

      Narrower than `:update` on purpose. The admin form is built from an action's
      accepted fields, and `:update` accepts `status` -- so the form that exists to
      set a channel id would also be a way to move an event between states without
      going through the actions that do that properly.
      """

      accept [:discord_guild_id, :discord_channel_id, :registration_closes_at, :prize_pool]
    end

    update :open_registration do
      description """
      Marks the event open and announces it in its Discord channel.

      The announcement is enqueued rather than sent inline: posting to Discord is
      a network call, and an event that opened but failed to announce should be
      retried, not rolled back.
      """

      accept []
      require_atomic? false

      change set_attribute(:status, :open)
      change {Yabet.Bingo.Changes.AnnounceRegistration, []}
    end
  end

  aggregates do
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
    calculate :registration_open?,
              :boolean,
              expr(
                status == :open and
                  (is_nil(registration_closes_at) or registration_closes_at > now())
              ),
              description: "Whether `/register` should still be accepted for this event."
  end

  validations do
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
