defmodule Yabet.Bingo.Board do
  @moduledoc """
  The grid of an event: how big it is, and the tiles on it.

  A board is always full. Creating one lays out every tile blank, and resizing
  adds or removes them, so nothing else has to consider a missing square.
  """

  use Ash.Resource,
    otp_app: :yabet,
    domain: Yabet.Bingo,
    data_layer: AshPostgres.DataLayer,
    notifiers: [Yabet.Bingo.BoardNotifier]

  @sizes [3, 4, 5, 6] 6]

  postgres do
    table "boards"
    repo Yabet.Repo

    references do
      reference :event, on_delete: :delete
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :size, :integer do
      allow_nil? false
      description "Rows and columns; boards are square."
      public? true
    end

    timestamps()
  end

  relationships do
    belongs_to :event, Yabet.Bingo.Event, allow_nil?: false, public?: true
    has_many :tiles, Yabet.Bingo.Tile, sort: [row: :asc, column: :asc], public?: true
  end

  identities do
    identity :unique_event, [:event_id], message: "already has a board"
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      primary? true
      accept [:event_id, :size]
      change {Yabet.Bingo.Changes.LayOutTiles, []}
    end

    update :resize do
      description """
      Changes the size, keeping every tile at its row and column.

      Refused when a tile that would fall off the edge has something on it: that
      is work, and possibly approved submissions, to lose to a misclick.
      """

      accept [:size]
      require_atomic? false
      change {Yabet.Bingo.Changes.LayOutTiles, []}
    end

    read :for_event do
      argument :event_id, :uuid, allow_nil?: false
      get? true
      filter expr(event_id == ^arg(:event_id))
    end
  end

  validations do
    validate attribute_in(:size, @sizes), message: "must be 3, 4, 5 or 6"
  end

  @doc "The sizes a board can have."
  @spec sizes() :: [pos_integer()]
  def sizes, do: @sizes
end
