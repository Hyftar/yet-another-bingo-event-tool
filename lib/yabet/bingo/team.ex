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
    notifiers: [Yabet.Bingo.RosterNotifier, Yabet.Bingo.BoardNotifier]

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
    default_accept [:team_name, :webhook_url, :event_id]

    create :create, primary?: true
    update :update, primary?: true

    update :rename do
      accept [:team_name]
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
