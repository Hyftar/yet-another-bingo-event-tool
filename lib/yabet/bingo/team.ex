defmodule Yabet.Bingo.Team do
  @moduledoc """
  A team competing in one event.

  Wraps the pre-Ash `teams` table, which is why the primary key is an integer
  rather than a uuid like every other resource here. Two reasons to leave it that
  way: the four existing rows keep their ids, and `Yabet.Workers.DaySummaryWorker`
  jobs carry `%{team_id: id}` in their args, so an in-flight job queued before a
  deploy still resolves afterwards.

  `Yabet.Schemas.Team` is the old Ecto schema over the same table. It stays until
  the summary workers move across; it simply does not select `event_id`.
  """

  use Ash.Resource,
    otp_app: :yabet,
    domain: Yabet.Bingo,
    data_layer: AshPostgres.DataLayer,
    notifiers: [
      Yabet.Bingo.RosterNotifier,
      Yabet.Bingo.BoardNotifier,
      Yabet.Bingo.CompetitionNotifier
    ]

  postgres do
    table "teams"
    repo Yabet.Repo

    references do
      reference :event, on_delete: :delete, index?: true
    end
  end

  attributes do
    integer_primary_key :id

    attribute :team_name, :string do
      allow_nil? false
      constraints max_length: 255, trim?: true, allow_empty?: false
      public? true
    end

    attribute :webhook_url, :string do
      description "Discord webhook the team's daily summary is posted to. A secret: never log it."
      sensitive? true
      public? true
    end

    attribute :discord_channel_id, :string do
      constraints max_length: 32

      description """
      The team's own channel, typed in by an admin or filled in when the app creates
      one. A string, because snowflakes are 64-bit.
      """

      public? true
    end

    attribute :discord_created_channel_id, :string do
      constraints max_length: 32

      description """
      The channel the app created, which stays here when the admin picks another one.
      The app only ever changes the members of this one. See `Yabet.Bingo.TeamChannel`.
      """
    end

    attribute :discord_welcome_message_id, :string do
      constraints max_length: 32
      description "The first message in the created channel, once it is posted."
    end

    attribute :board_updates, :boolean do
      allow_nil? false
      default true
      description "Whether the team's board is posted to its channel while the event is played."
      public? true
    end

    attribute :board_updates_cron, :string do
      constraints max_length: 100

      description """
      When the team's board is posted, as `Yabet.Cron` reads it. `nil` follows the
      schedule of the event.
      """

      public? true
    end

    attribute :board_updates_timezone, :string do
      constraints max_length: 100
      description "The IANA zone `board_updates_cron` is written in."
      public? true
    end

    attribute :board_updates_since, :utc_datetime_usec do
      description """
      When the schedule or the channel last changed. Nothing due before that is posted.
      """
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

    has_many :participants, Yabet.Bingo.Participant do
      destination_attribute :team_id
      public? true
    end
  end

  actions do
    defaults [:read]

    default_accept [
      :team_name,
      :webhook_url,
      :event_id,
      :discord_channel_id,
      :board_updates,
      :board_updates_cron,
      :board_updates_timezone
    ]

    create :create, primary?: true
    update :update, primary?: true

    update :rename do
      accept [:team_name]
    end

    update :configure do
      description "What the admin sets on the teams tab. See `Yabet.Bingo.ConfiguredTeam`."

      accept [
        :discord_channel_id,
        :board_updates,
        :board_updates_cron,
        :board_updates_timezone
      ]

      require_atomic? false

      change {Yabet.Bingo.Changes.StampBoardUpdateSchedule, also: [:discord_channel_id]}
    end

    update :connect_channel do
      description """
      Notes the channel the app has just created. Stale when the team has been given
      one in the meantime. Only `Yabet.Bingo.TeamChannel` should use this.
      """

      accept []
      require_atomic? false
      argument :channel_id, :string, allow_nil?: false

      change filter(expr(is_nil(discord_channel_id)))
      change set_attribute(:discord_channel_id, arg(:channel_id))
      change set_attribute(:discord_created_channel_id, arg(:channel_id))
      change set_attribute(:discord_welcome_message_id, nil)
      change set_attribute(:board_updates_since, &DateTime.utc_now/0)
    end

    update :reconnect_channel do
      description "Goes back to the channel created earlier, for a team that has none."
      accept []
      require_atomic? false
      argument :channel_id, :string, allow_nil?: false

      change filter(
               expr(
                 is_nil(discord_channel_id) and discord_created_channel_id == ^arg(:channel_id)
               )
             )

      change set_attribute(:discord_channel_id, arg(:channel_id))
      change set_attribute(:board_updates_since, &DateTime.utc_now/0)
    end

    update :disconnect_channel do
      description "Forgets the created channel, once it is gone from Discord."
      accept []
      require_atomic? false

      change filter(expr(discord_channel_id == discord_created_channel_id))
      change set_attribute(:discord_channel_id, nil)
      change set_attribute(:discord_created_channel_id, nil)
      change set_attribute(:discord_welcome_message_id, nil)
    end

    update :note_welcome do
      accept [:discord_welcome_message_id]
    end

    create :restore do
      description "Puts back a deleted one. Only `Yabet.Bingo.RemovedTeam` should use this."
      accept []

      argument :fields, :map do
        allow_nil? false
        description "Its attributes as they were, the id included."
      end

      change fn changeset, _context ->
        fields = Ash.Changeset.get_argument(changeset, :fields) || %{}
        Ash.Changeset.force_change_attributes(changeset, fields)
      end
    end

    destroy :remove do
      description "Deletes it, leaving its players without a team. See `Yabet.Bingo.RemovedTeam`."
      primary? true
      require_atomic? false
      validate {Yabet.Bingo.Validations.NoResults, []}
    end

    read :for_event do
      argument :event_id, :uuid, allow_nil?: false
      filter expr(event_id == ^arg(:event_id))
      prepare build(sort: [team_name: :asc])
    end
  end

  validations do
    validate {Yabet.Bingo.Validations.Snowflake, attribute: :discord_channel_id}
    validate Yabet.Bingo.Validations.BoardUpdateSchedule

    validate present(:board_updates_timezone) do
      where present(:board_updates_cron)
      message "is required"
    end
  end

  aggregates do
    count :member_count, :participants do
      description "Everybody on it, withdrawn ones included."
    end
  end

  calculations do
    calculate :notifiable?,
              :boolean,
              expr(not is_nil(webhook_url) and webhook_url != ""),
              description: "Whether the team has somewhere for its summary to go."
  end
end
