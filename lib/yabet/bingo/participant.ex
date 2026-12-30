defmodule Yabet.Bingo.Participant do
  @moduledoc """
  One human taking part in one event.

  Scoped to an event, because team membership is: the same person in next
  season's bingo is a different participant on a different team. What follows
  them across events is their OSRS accounts, which live in `Yabet.Osrs`.

  Identity is the Discord user id, since registration happens entirely through
  Discord and a player never creates an account here. It is nullable only so the
  legacy backfill can land: the pre-Ash `players` table recorded a username and
  nothing else, so those rows become participants with no Discord id, waiting for
  the player to register properly. Postgres treats NULLs as distinct in a unique
  index, so any number of them coexist under `unique_discord_user_per_event`
  without inventing fake ids.

  That backfill creates one participant per OSRS account, so the same human shows
  up several times over. `Yabet.Bingo.merge_participants/3` is how an admin
  collapses them.
  """

  use Ash.Resource,
    otp_app: :yabet,
    domain: Yabet.Bingo,
    data_layer: AshPostgres.DataLayer,
    notifiers: [Yabet.Bingo.RosterNotifier, Yabet.Bingo.CompetitionNotifier]

  postgres do
    table "participants"
    repo Yabet.Repo

    references do
      reference :event, on_delete: :delete, index?: true
      reference :team, on_delete: :nilify, index?: true
    end

    # Ash needs the SQL form of each identity's `where` so it can emit a partial
    # unique index.
    identity_wheres_to_sql unique_discord_user_per_event: "discord_user_id IS NOT NULL"

    custom_indexes do
      # Redundant on its own -- `id` is already the primary key -- but Postgres
      # requires a unique index on exactly these columns to be the target of the
      # composite foreign key `participant_accounts` uses to pin `event_id`.
      index [:id, :event_id],
        unique: true,
        name: "participants_id_event_id_index"
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :discord_user_id, :string do
      constraints max_length: 32

      description """
      Discord snowflake. A string, because snowflakes are 64-bit and would lose
      precision anywhere they touch JSON.
      """

      public? true
    end

    attribute :discord_username, :string do
      constraints max_length: 64
      description "Denormalized for the review UI, so listing a queue needs no Discord call."
      public? true
    end

    attribute :status, :atom do
      allow_nil? false
      default :active
      constraints one_of: [:active, :withdrawn]
      public? true
    end

    attribute :joined_at, :utc_datetime_usec do
      allow_nil? false
      default &DateTime.utc_now/0
      public? true
    end

    timestamps()
  end

  relationships do
    belongs_to :event, Yabet.Bingo.Event do
      source_attribute :event_id
      attribute_type :uuid
      allow_nil? false
      public? true
    end

    belongs_to :team, Yabet.Bingo.Team do
      source_attribute :team_id
      attribute_type :integer
      allow_nil? true
      public? true
    end

    has_many :participant_accounts, Yabet.Bingo.ParticipantAccount do
      destination_attribute :participant_id
      public? true
    end

    many_to_many :accounts, Yabet.Osrs.Account do
      through Yabet.Bingo.ParticipantAccount
      source_attribute_on_join_resource :participant_id
      destination_attribute_on_join_resource :osrs_account_id
      public? true
    end
  end

  identities do
    identity :unique_discord_user_per_event, [:event_id, :discord_user_id] do
      # Legacy rows have no Discord id. Leaving NULLs distinct (the Postgres
      # default) is what lets all of them coexist, so do not set
      # `nils_distinct? false` here.
      where expr(not is_nil(discord_user_id))
    end
  end

  aggregates do
    count :account_count, :participant_accounts do
      description "How many OSRS accounts this participant has registered."
    end
  end

  actions do
    defaults [:read, :destroy]
    default_accept [:discord_user_id, :discord_username, :status, :joined_at, :team_id]

    create :create do
      primary? true
      accept [:event_id, :team_id, :discord_user_id, :discord_username, :status, :joined_at]
    end

    update :update do
      primary? true
      accept [:discord_username, :status, :team_id]
      require_atomic? false
    end

    update :assign_team do
      accept [:team_id]
      require_atomic? false
    end

    update :withdraw do
      accept []
      require_atomic? false
      change set_attribute(:status, :withdrawn)
    end

    read :for_event do
      argument :event_id, :uuid, allow_nil?: false
      filter expr(event_id == ^arg(:event_id))
    end

    read :by_discord_user do
      argument :event_id, :uuid, allow_nil?: false
      argument :discord_user_id, :string, allow_nil?: false
      get? true

      filter expr(event_id == ^arg(:event_id) and discord_user_id == ^arg(:discord_user_id))
    end
  end

  changes do
    change Yabet.Bingo.Changes.SyncChannelAccess, on: [:create, :update]
  end

  validations do
    validate {Yabet.Bingo.Validations.TeamInEvent, []}, on: [:create, :update]
  end
end
