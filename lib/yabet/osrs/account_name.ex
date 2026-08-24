defmodule Yabet.Osrs.AccountName do
  @moduledoc """
  Temporal table of every name an OSRS account has held.

  One row per interval, `[valid_from, valid_to)`, with `valid_to` null on the
  current name. A GiST exclusion constraint makes overlapping intervals for one
  account impossible at the database level, so a bad sync cannot leave the
  history ambiguous.

  This is what lets a submission naming an RSN resolve to the right account even
  after that account renamed:

      Yabet.Osrs.name_at("zezima", ~U[2026-08-20 12:00:00Z])

  ## Accuracy limits

  These are limits of WOM's data, not bugs here, and callers cross-checking
  submissions have to account for them:

    * `valid_from` on a WOM-sourced interval is the change's `resolvedAt` -- when
      WOM *resolved* the rename, not when it happened in game. WOM can lag by
      hours or days, so a submission near a rename may land in the neighbouring
      interval. `Yabet.Osrs.resolve_name/3` treats that as a soft match rather
      than a mismatch.
    * The change list can be missing the account's current name entirely.
      `Yabet.Osrs.NameHistory.build/2` closes that gap with a `:wom_current` row.
  """

  use Ash.Resource,
    otp_app: :yabet,
    domain: Yabet.Osrs,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "osrs_account_names"
    repo Yabet.Repo

    references do
      reference :account, on_delete: :delete, index?: true
    end

    identity_wheres_to_sql unique_wom_name_change: "wom_name_change_id IS NOT NULL"

    custom_indexes do
      index [:username, :valid_from],
        name: "osrs_account_names_username_valid_from_index",
        message: "must not repeat a name interval"
    end

    custom_statements do
      # The exclusion constraint, not a unique index, is what makes the history
      # unambiguous: two rows for one account may not cover the same instant.
      # `tsrange` defaults to `[)` bounds, which is exactly the half-open interval
      # the read actions filter on, and a null `valid_to` becomes an unbounded
      # upper edge.
      #
      # `tsrange` and not `tstzrange`: Ecto maps `:utc_datetime_usec` to
      # `timestamp WITHOUT time zone`, so `tstzrange` would have to cast using
      # the session's TimeZone, which is not IMMUTABLE and cannot appear in an
      # index expression. Every timestamp here is UTC by convention anyway.
      #
      # Needs `btree_gist` for `=` on a uuid; see
      # `Yabet.Repo.installed_extensions/0`.
      statement :osrs_account_names_no_overlap do
        up """
        ALTER TABLE osrs_account_names
        ADD CONSTRAINT osrs_account_names_no_overlap
        EXCLUDE USING gist (
          osrs_account_id WITH =,
          tsrange(valid_from, valid_to) WITH &&
        )
        """

        down """
        ALTER TABLE osrs_account_names
        DROP CONSTRAINT osrs_account_names_no_overlap
        """
      end
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :username, :string do
      allow_nil? false
      constraints max_length: 30
      description "Normalized (lowercase, spaces). What matching compares."
      public? true
    end

    attribute :display_name, :string do
      allow_nil? false
      constraints max_length: 30
      public? true
    end

    attribute :valid_from, :utc_datetime_usec do
      allow_nil? false
      description "Inclusive start of the interval."
      public? true
    end

    attribute :valid_to, :utc_datetime_usec do
      description "Exclusive end of the interval. Null means this is the current name."
      public? true
    end

    attribute :source, :atom do
      allow_nil? false
      constraints one_of: [:wom_registration, :wom_name_change, :wom_current, :manual]

      description """
      How we know about this interval, which is also how much to trust its
      `valid_from`:

        * `:wom_name_change` - opened by a WOM change record, so `valid_from` is
          that change's `resolvedAt`. Approximate; see the moduledoc.
        * `:wom_registration` - the name the account already had when WOM first
          saw it. Opens at `wom_registered_at`, closed by the first change.
        * `:wom_current` - inferred from the account's present name because no
          change record covers it. `valid_from` is a lower bound, not an event.
        * `:manual` - an admin corrected it.

      """

      public? true
    end

    attribute :wom_name_change_id, :integer do
      description """
      WOM's id for the change that opened this interval. The idempotency key: a
      retried sync upserts on it instead of inserting a duplicate interval.
      """

      public? true
    end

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
    identity :unique_wom_name_change, [:wom_name_change_id] do
      # Only WOM-sourced rows carry an id; inferred and manual rows leave it null
      # and must not collide with each other.
      where expr(not is_nil(wom_name_change_id))
    end

    identity :unique_interval_start, [:osrs_account_id, :valid_from]
  end

  actions do
    defaults [:read, :destroy]

    default_accept [
      :username,
      :display_name,
      :valid_from,
      :valid_to,
      :source,
      :wom_name_change_id
    ]

    create :create do
      primary? true

      accept [
        :osrs_account_id,
        :username,
        :display_name,
        :valid_from,
        :valid_to,
        :source,
        :wom_name_change_id
      ]

      change {Yabet.Osrs.Changes.NormalizeUsername, []}
    end

    update :close_interval do
      description "Sets the end of an open interval, when a later name supersedes it."
      accept [:valid_to]
      require_atomic? false
    end

    read :for_account do
      argument :osrs_account_id, :uuid, allow_nil?: false
      filter expr(osrs_account_id == ^arg(:osrs_account_id))
      prepare build(sort: [valid_from: :asc])
    end

    read :at do
      description """
      The interval covering `as_of` for a name. At most one row can match, because
      the exclusion constraint forbids overlaps.
      """

      argument :username, :string, allow_nil?: false
      argument :as_of, :utc_datetime_usec, allow_nil?: false
      get? true

      prepare {Yabet.Osrs.Preparations.NormalizeUsernameArg, []}

      # `[valid_from, valid_to)`, the same bounds the tsrange in the exclusion
      # constraint uses. Plain comparisons rather than a range operator, so the
      # btree index on (username, valid_from) serves it.
      filter expr(
               username == ^arg(:username) and valid_from <= ^arg(:as_of) and
                 (is_nil(valid_to) or valid_to > ^arg(:as_of))
             )
    end

    read :near do
      description """
      Intervals for a name that touch a window around `as_of`.

      Used to soften the WOM lag described in the moduledoc: an interval that
      starts or ends inside the grace window is a plausible match for a
      submission at `as_of` even though it does not strictly contain it.
      """

      argument :username, :string, allow_nil?: false
      argument :as_of, :utc_datetime_usec, allow_nil?: false

      argument :grace_seconds, :integer do
        allow_nil? false
        default 172_800
        constraints min: 0
      end

      prepare {Yabet.Osrs.Preparations.NormalizeUsernameArg, []}
      prepare build(sort: [valid_from: :asc])

      filter expr(
               username == ^arg(:username) and
                 valid_from <= datetime_add(^arg(:as_of), ^arg(:grace_seconds), :second) and
                 (is_nil(valid_to) or
                    valid_to > datetime_add(^arg(:as_of), -(^arg(:grace_seconds)), :second))
             )
    end
  end
end
