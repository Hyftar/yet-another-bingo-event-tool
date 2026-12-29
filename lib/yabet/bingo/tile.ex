defmodule Yabet.Bingo.Tile do
  @moduledoc """
  One square of a board.

  What completes it is a tree of `Yabet.Bingo.Requirement`s. The root of that
  tree is always a group and is created along with the tile, so "all of these",
  "any of these" and "three of these" are settings on something that is already
  there rather than a wrapper an admin has to add first.
  """

  use Ash.Resource,
    otp_app: :yabet,
    domain: Yabet.Bingo,
    data_layer: AshPostgres.DataLayer,
    notifiers: [Yabet.Bingo.BoardNotifier]

  postgres do
    table "tiles"
    repo Yabet.Repo

    references do
      reference :board, on_delete: :delete
      reference :image_item, on_delete: :nilify
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :row, :integer, allow_nil?: false, constraints: [min: 0], public?: true
    attribute :column, :integer, allow_nil?: false, constraints: [min: 0], public?: true

    attribute :name, :string do
      constraints max_length: 100
      description "Blank until an admin fills the tile in."
      public? true
    end

    attribute :description, :string, constraints: [max_length: 1000], public?: true

    attribute :points, :integer do
      allow_nil? false
      default 1
      constraints min: 0
      public? true
    end

    timestamps()
  end

  relationships do
    belongs_to :board, Yabet.Bingo.Board, allow_nil?: false, public?: true

    belongs_to :image_item, Yabet.Osrs.Item do
      description "The item whose icon illustrates the tile. It has no part in completing it."
      public? true
    end

    has_many :requirements, Yabet.Bingo.Requirement do
      sort position: :asc, inserted_at: :asc
      public? true
    end

    has_many :overrides, Yabet.Bingo.TileOverride, public?: true
  end

  identities do
    identity :unique_square, [:board_id, :row, :column]
  end

  aggregates do
    count :goal_count, :requirements do
      filter expr(kind != :group)
    end

    count :group_count, :requirements do
      filter expr(kind == :group and not is_nil(parent_id))
    end

    count :override_count, :overrides
  end

  calculations do
    calculate :blank?,
              :boolean,
              expr(
                is_nil(name) and is_nil(description) and is_nil(image_item_id) and
                  goal_count == 0 and group_count == 0 and override_count == 0
              ),
              description: "Whether nothing would be lost by removing it."
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      primary? true
      accept [:board_id, :row, :column, :name, :description, :points]

      change after_action(fn _changeset, tile, context ->
               Yabet.Bingo.Requirement
               |> Ash.Changeset.for_create(
                 :create_root,
                 %{tile_id: tile.id},
                 Ash.Context.to_opts(context)
               )
               |> Ash.create!()

               {:ok, tile}
             end)
    end

    update :update do
      primary? true
      accept [:name, :description, :points]
    end

    update :set_image do
      description "Pick the item shown on the tile, or `nil` for none."
      accept [:image_item_id]
    end

    update :place do
      description "Used by `Yabet.Bingo.ArrangeTiles`, which keeps two tiles off the same square."
      accept [:row, :column]
    end
  end
end
