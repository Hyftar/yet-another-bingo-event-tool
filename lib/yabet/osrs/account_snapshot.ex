defmodule Yabet.Osrs.AccountSnapshot do
  @moduledoc """
  Temporal table of the stat snapshots we have pulled for an account.

  One row per WOM snapshot, holding its `data` payload verbatim as JSONB: 25
  skills, 71 bosses, 15 activities and 2 computed metrics. Storing it whole means
  any metric can be checked later without having decided up front which ones
  mattered, and WOM only keeps snapshots for so long.

  Intervals work like `Yabet.Osrs.AccountName`: `[valid_from, valid_to)` with a
  null `valid_to` on the newest snapshot, guarded by a GiST exclusion constraint.
  `valid_from` is always the snapshot's own `captured_at` and `valid_to` the next
  one's, which turns "what did this account look like when that screenshot was
  posted" into one indexed range lookup:

      Yabet.Osrs.snapshot_at(account_id, submission.submitted_at)

  ## What this is for

  Validation, not scoring. The board is scored from WOM competition gains in
  `Yabet.BingoTools.MetricSummarizer`. These rows exist so an admin reviewing a
  submission can see what the account's experience actually was at that moment --
  which is how an old screenshot gets caught -- and so re-opening a submission
  costs no WOM requests.

  Because nothing is scored from this, a missed sync is not a correctness bug. It
  only widens the gap between snapshots, and so the window an admin has to judge
  by eye.
  """

  use Ash.Resource,
    otp_app: :yabet,
    domain: Yabet.Osrs,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "osrs_account_snapshots"
    repo Yabet.Repo

    references do
      reference :account, on_delete: :delete, index?: true
    end

    identity_wheres_to_sql unique_wom_snapshot: "wom_snapshot_id IS NOT NULL"

    custom_indexes do
      index [:osrs_account_id, :captured_at],
        name: "osrs_account_snapshots_account_captured_at_index"
    end

    custom_statements do
      statement :osrs_account_snapshots_no_overlap do
        up """
        ALTER TABLE osrs_account_snapshots
        ADD CONSTRAINT osrs_account_snapshots_no_overlap
        EXCLUDE USING gist (
          osrs_account_id WITH =,
          tsrange(valid_from, valid_to) WITH &&
        )
        """

        down """
        ALTER TABLE osrs_account_snapshots
        DROP CONSTRAINT osrs_account_snapshots_no_overlap
        """
      end
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :wom_snapshot_id, :integer do
      description """
      WOM's snapshot id. The idempotency key: a retried sync job upserts on it
      rather than inserting the same snapshot twice.
      """

      public? true
    end

    attribute :captured_at, :utc_datetime_usec do
      allow_nil? false
      description "WOM's `createdAt`: when the hiscores were read."
      public? true
    end

    attribute :imported_at, :utc_datetime_usec do
      description "WOM's `importedAt`, set only on snapshots WOM backfilled from CML."
      public? true
    end

    attribute :valid_from, :utc_datetime_usec do
      allow_nil? false

      description "Always equal to `captured_at`. Kept separate so the interval reads like the name table."

      public? true
    end

    attribute :valid_to, :utc_datetime_usec do
      description "The next snapshot's `captured_at`. Null on the newest."
      public? true
    end

    attribute :data, :map do
      allow_nil? false
      default %{}

      description """
      WOM's `snapshot.data` verbatim, with `skills`, `bosses`, `activities` and
      `computed` keys. Unranked metrics are left as WOM's `-1` in here; the
      extracted columns below normalize them to nil instead.
      """

      public? true
    end

    # Extracted so the review page can render headline numbers without digging
    # through JSONB on every row.
    attribute :overall_experience, :integer, public?: true
    attribute :total_level, :integer, public?: true
    attribute :ehp, :decimal, public?: true
    attribute :ehb, :decimal, public?: true

    timestamps()
  end

  relationships do
    belongs_to :account, Yabet.Osrs.Account do
      source_attribute :osrs_account_id
      allow_nil? false
      public? true
    end
  end

  identities do
    identity :unique_wom_snapshot, [:wom_snapshot_id] do
      where expr(not is_nil(wom_snapshot_id))
    end

    identity :unique_interval_start, [:osrs_account_id, :valid_from]
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      primary? true

      accept [
        :osrs_account_id,
        :wom_snapshot_id,
        :captured_at,
        :imported_at,
        :valid_to,
        :data,
        :overall_experience,
        :total_level,
        :ehp,
        :ehb
      ]

      # The interval always opens where the snapshot was captured; there is no
      # case where a caller should set these apart.
      change fn changeset, _context ->
        case Ash.Changeset.fetch_change(changeset, :captured_at) do
          {:ok, captured_at} ->
            Ash.Changeset.force_change_attribute(changeset, :valid_from, captured_at)

          :error ->
            changeset
        end
      end
    end

    update :close_interval do
      description "Ends this snapshot's interval where the next one begins."
      accept [:valid_to]
      require_atomic? false
    end

    read :for_account do
      argument :osrs_account_id, :uuid, allow_nil?: false
      filter expr(osrs_account_id == ^arg(:osrs_account_id))
      prepare build(sort: [captured_at: :desc])
    end

    read :at do
      description "The snapshot in force at `as_of`, or nothing if we have none that old."
      argument :osrs_account_id, :uuid, allow_nil?: false
      argument :as_of, :utc_datetime_usec, allow_nil?: false
      get? true

      filter expr(
               osrs_account_id == ^arg(:osrs_account_id) and valid_from <= ^arg(:as_of) and
                 (is_nil(valid_to) or valid_to > ^arg(:as_of))
             )
    end

    read :current do
      description "The newest snapshot we hold for an account."
      argument :osrs_account_id, :uuid, allow_nil?: false
      get? true
      filter expr(osrs_account_id == ^arg(:osrs_account_id) and is_nil(valid_to))
    end
  end
end
