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
      :max_accounts_per_participant,
      :discord_guild_id,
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
  end

  validations do
    validate compare(:ends_at, greater_than: :starts_at) do
      where [present(:starts_at), present(:ends_at)]
      message "must be after the start"
    end
  end
end
