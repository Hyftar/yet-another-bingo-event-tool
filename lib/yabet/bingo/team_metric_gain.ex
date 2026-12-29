defmodule Yabet.Bingo.TeamMetricGain do
  @moduledoc """
  What a team has gained in one metric over the event, as of the last sync.

  Kept per metric rather than per goal, so several goals on the same metric cost
  one Wise Old Man request between them and a goal's target can be edited
  without fetching anything. Written by `Yabet.Workers.SyncMetricGainsWorker`.
  """

  use Ash.Resource,
    otp_app: :yabet,
    domain: Yabet.Bingo,
    data_layer: AshPostgres.DataLayer,
    notifiers: [Yabet.Bingo.BoardNotifier]

  postgres do
    table "team_metric_gains"
    repo Yabet.Repo

    references do
      reference :event, on_delete: :delete, index?: true
      reference :team, on_delete: :delete
    end
  end

  attributes do
    uuid_primary_key :id
    attribute :metric, :string, allow_nil?: false, public?: true
    attribute :gained, :integer, allow_nil?: false, public?: true
    timestamps()
  end

  relationships do
    belongs_to :event, Yabet.Bingo.Event, allow_nil?: false, public?: true

    belongs_to :team, Yabet.Bingo.Team,
      attribute_type: :integer,
      allow_nil?: false,
      public?: true
  end

  identities do
    identity :unique_metric_per_team, [:team_id, :metric]
  end

  actions do
    defaults [:read]

    create :record do
      primary? true
      accept [:event_id, :team_id, :metric, :gained]
      upsert? true
      upsert_identity :unique_metric_per_team
      upsert_fields [:gained, :updated_at]
    end
  end
end
