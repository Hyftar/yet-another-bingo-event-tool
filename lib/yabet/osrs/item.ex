defmodule Yabet.Osrs.Item do
  @moduledoc """
  An OSRS item, as the OSRS Wiki describes it.

  Filled by `mix yabet.import_items` and never by hand: re-running the import
  brings every row back to what the wiki says. Nothing schedules it, because the
  list only changes when the game does.

  One row per in-game item id. A wiki page with several versions -- a charged and
  an uncharged trident, say -- is several rows sharing a `name` and told apart by
  `variant`; `default_variant` marks the one the wiki leads with, which is nearly
  always the one somebody searching for the name means.
  """

  use Ash.Resource,
    otp_app: :yabet,
    domain: Yabet.Osrs,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "osrs_items"
    repo Yabet.Repo
  end

  attributes do
    uuid_primary_key :id

    attribute :game_id, :integer do
      allow_nil? false
      description "The id the game itself uses. What re-imports are matched on."
      public? true
    end

    attribute :name, :string, allow_nil?: false, public?: true

    attribute :variant, :string do
      description "The wiki's version name, when one page covers several items."
      public? true
    end

    attribute :default_variant, :boolean, allow_nil?: false, default: true, public?: true
    attribute :examine, :string, public?: true

    attribute :image, :string do
      description "File name on the wiki. `Yabet.Osrs.Wiki.image_url/1` makes it a URL."
      public? true
    end

    attribute :members, :boolean, allow_nil?: false, default: false, public?: true
    attribute :tradeable, :boolean, allow_nil?: false, default: false, public?: true
    attribute :collection_log, :boolean, allow_nil?: false, default: false, public?: true

    attribute :collection_log_tabs, {:array, :string} do
      allow_nil? false
      default []
      description "The collection log pages it appears on, such as \"Chambers of Xeric\"."
      public? true
    end

    attribute :obtainable, :boolean do
      allow_nil? false
      default true

      description """
      Whether it can be obtained in the main game today. False for discontinued
      items and for those only ever seen in a beta, a Deadman season or an
      interface. See `Yabet.Osrs.Items.Normalizer`.
      """

      public? true
    end

    timestamps()
  end

  identities do
    identity :unique_game_id, [:game_id]
  end

  actions do
    defaults [:read]

    create :import do
      primary? true

      accept [
        :game_id,
        :name,
        :variant,
        :default_variant,
        :examine,
        :image,
        :members,
        :tradeable,
        :collection_log,
        :collection_log_tabs,
        :obtainable
      ]

      upsert? true
      upsert_identity :unique_game_id

      upsert_fields [
        :name,
        :variant,
        :default_variant,
        :examine,
        :image,
        :members,
        :tradeable,
        :collection_log,
        :collection_log_tabs,
        :obtainable,
        :updated_at
      ]
    end

    read :browse do
      description """
      A page of items, all of them unless narrowed.

      `query` matches part of the name, or the whole game id. Each flag is `nil` for
      either, and `true` or `false` for only those that are or are not.
      """

      argument :query, :string
      argument :members, :boolean
      argument :tradeable, :boolean
      argument :obtainable, :boolean
      argument :collection_log, :boolean
      argument :collection_log_tab, :string

      pagination offset?: true, countable: true, default_limit: 50, max_page_size: 100

      filter expr(
               is_nil(^arg(:query)) or
                 fragment("position(lower(?) in lower(?)) > 0", ^arg(:query), name) or
                 fragment("?::text = ?", game_id, ^arg(:query))
             )

      filter expr(is_nil(^arg(:members)) or members == ^arg(:members))
      filter expr(is_nil(^arg(:tradeable)) or tradeable == ^arg(:tradeable))
      filter expr(is_nil(^arg(:obtainable)) or obtainable == ^arg(:obtainable))
      filter expr(is_nil(^arg(:collection_log)) or collection_log == ^arg(:collection_log))

      filter expr(
               is_nil(^arg(:collection_log_tab)) or
                 fragment("? = any(?)", ^arg(:collection_log_tab), collection_log_tabs)
             )

      # With something to search for, the closest names first, as in `:search`.
      prepare fn query, _context ->
        if Ash.Query.get_argument(query, :query) do
          Ash.Query.sort(query,
            default_variant: :desc,
            name_length: :asc,
            name: :asc,
            game_id: :asc
          )
        else
          Ash.Query.sort(query, name: :asc, default_variant: :desc, game_id: :asc)
        end
      end
    end

    read :named do
      description "Every item going by exactly this name, the wiki's leading one first."
      argument :name, :string, allow_nil?: false
      filter expr(name == ^arg(:name))
      prepare build(sort: [default_variant: :desc, game_id: :asc])
    end

    read :search do
      description """
      Items whose name contains `query`, best match first: the wiki's leading
      variant, then the shortest name, which is what puts "Abyssal whip" ahead of
      everything that merely mentions one.

      Each flag narrows the results only when it is true.
      """

      argument :query, :string, allow_nil?: false
      argument :collection_log_only, :boolean, default: false
      argument :tradeable_only, :boolean, default: false
      argument :free_to_play_only, :boolean, default: false
      argument :obtainable_only, :boolean, default: true

      filter expr(
               fragment(
                 "position(lower(?) in lower(?)) > 0",
                 ^arg(:query),
                 name
               )
             )

      filter expr(not (^arg(:collection_log_only)) or collection_log)
      filter expr(not (^arg(:tradeable_only)) or tradeable)
      filter expr(not (^arg(:free_to_play_only)) or not members)
      filter expr(not (^arg(:obtainable_only)) or obtainable)

      prepare build(
                sort: [default_variant: :desc, name_length: :asc, name: :asc, game_id: :asc],
                limit: 20
              )
    end
  end

  calculations do
    calculate :name_length, :integer, expr(string_length(name))
  end
end
