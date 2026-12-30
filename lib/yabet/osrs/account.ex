defmodule Yabet.Osrs.Account do
  @moduledoc """
  An Old School RuneScape account, as Wise Old Man knows it.

  Keyed on `wom_player_id`, not on a name. That is the whole point: WOM's player
  id survives renames, so an account's history stays continuous across them. It
  also keeps two different accounts apart when one takes over the other's RSN --
  WOM archives the old player and mints a new id, and because we key on the id we
  never merge their histories. `Yabet.WOM.Players.archives/1` surfaces those.

  Global, not event-scoped: the same account plays in several bingos.
  """

  use Ash.Resource,
    otp_app: :yabet,
    domain: Yabet.Osrs,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "osrs_accounts"
    repo Yabet.Repo
  end

  attributes do
    uuid_primary_key :id

    attribute :wom_player_id, :integer do
      allow_nil? false
      constraints min: 1
      description "WOM's player id. Stable across renames, which is why it is the key."
      public? true
    end

    attribute :username, :string do
      allow_nil? false
      constraints max_length: 30
      description "Normalized form (lowercase, spaces): what name matching compares against."
      public? true
    end

    attribute :display_name, :string do
      allow_nil? false
      constraints max_length: 30
      description "The name as WOM presents it, for display."
      public? true
    end

    attribute :account_type, :atom do
      allow_nil? false
      default :unknown
      constraints one_of: [:regular, :ironman, :hardcore, :ultimate, :unknown]
      public? true
    end

    attribute :build, :atom do
      allow_nil? false
      default :main
      constraints one_of: [:main, :f2p, :lvl3, :zerker, :def1, :hp10, :f2p_lvl3]
      public? true
    end

    attribute :wom_status, :atom do
      allow_nil? false
      default :active
      constraints one_of: [:active, :unranked, :flagged, :archived, :banned]
      description "WOM's own view of the account. `:archived` means the RSN was taken over."
      public? true
    end

    attribute :country, :string, constraints: [max_length: 2], public?: true
    attribute :combat_level, :integer, constraints: [min: 3, max: 126], public?: true

    attribute :wom_registered_at, :utc_datetime_usec do
      description "When WOM first saw the account. The left bound of its name history."
      public? true
    end

    attribute :wom_updated_at, :utc_datetime_usec, public?: true

    attribute :wom_last_changed_at, :utc_datetime_usec do
      description """
      When WOM last saw any of the account's data change. The cheap trigger for a
      name resync: if this has not moved, the name history cannot have either.
      """

      public? true
    end

    attribute :last_synced_at, :utc_datetime_usec do
      description "When we last pulled this account from WOM. Ours, not WOM's."
      public? true
    end

    attribute :names_synced_at, :utc_datetime_usec do
      description """
      When we last rebuilt this account's name history.

      Tracked separately from `last_synced_at` on purpose. Deciding "might this
      account have renamed?" means comparing what WOM knows against what we last
      read, and `last_synced_at` cannot answer that: every account sync sets it to
      now *and* refreshes `wom_last_changed_at`, so the former is always the later
      of the two and `wom_last_changed_at > last_synced_at` would never be true.
      Comparing against this column instead does work, because only a name resync
      moves it. See `Yabet.Workers.SyncNameChangesWorker`.
      """

      public? true
    end

    attribute :active_days, {:array, :date} do
      description "The recent days it gained experience on. See `Yabet.Osrs.Activity`."
    end

    attribute :known_days, {:array, :date} do
      description "The recent days we can tell about either way. The others are not idle days."
    end

    attribute :activity_synced_at, :utc_datetime_usec do
      description "When we last looked up the two above. Null if never."
      public? true
    end

    timestamps()
  end

  relationships do
    has_many :names, Yabet.Osrs.AccountName do
      destination_attribute :osrs_account_id
      sort valid_from: :asc
      public? true
    end

    has_many :snapshots, Yabet.Osrs.AccountSnapshot do
      destination_attribute :osrs_account_id
      sort captured_at: :desc
      public? true
    end

    has_one :current_snapshot, Yabet.Osrs.AccountSnapshot do
      destination_attribute :osrs_account_id
      filter expr(is_nil(valid_to))
      public? true
    end
  end

  identities do
    identity :unique_wom_player_id, [:wom_player_id]
  end

  actions do
    defaults [:read, :destroy]

    read :with_ids do
      argument :ids, {:array, :uuid}, allow_nil?: false
      filter expr(id in ^arg(:ids))
    end

    read :by_username do
      description """
      Looks an account up by its *current* name. For a name it used to hold, go
      through `Yabet.Osrs.AccountName` instead.
      """

      argument :username, :string, allow_nil?: false
      get? true

      prepare {Yabet.Osrs.Preparations.NormalizeUsernameArg, []}
      filter expr(username == ^arg(:username))
    end

    create :upsert_from_wom do
      description """
      Creates or updates the account from a WOM `PlayerDetails` payload.

      Upserts on `wom_player_id` so a rename updates the existing row rather than
      creating a second account for the same player.
      """

      upsert? true
      upsert_identity :unique_wom_player_id

      accept [
        :wom_player_id,
        :username,
        :display_name,
        :account_type,
        :build,
        :wom_status,
        :country,
        :combat_level,
        :wom_registered_at,
        :wom_updated_at,
        :wom_last_changed_at
      ]

      change set_attribute(:last_synced_at, &DateTime.utc_now/0)
      change {Yabet.Osrs.Changes.NormalizeUsername, []}
    end

    update :mark_names_synced do
      description "Records that the name history was just rebuilt from WOM."
      accept []
      change set_attribute(:names_synced_at, &DateTime.utc_now/0)
    end

    update :record_activity do
      description "Saves what `Yabet.Osrs.Activity` made of the last days."
      accept [:active_days, :known_days]
      change set_attribute(:activity_synced_at, &DateTime.utc_now/0)
    end
  end
end
