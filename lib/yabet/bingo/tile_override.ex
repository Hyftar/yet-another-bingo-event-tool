defmodule Yabet.Bingo.TileOverride do
  @moduledoc """
  An admin declaring a tile complete for a team, whatever its goals say.

  A row of its own rather than a flag, so lifting it puts the tile straight back
  to what the goals work out to.
  """

  use Ash.Resource,
    otp_app: :yabet,
    domain: Yabet.Bingo,
    data_layer: AshPostgres.DataLayer,
    notifiers: [Yabet.Bingo.BoardNotifier]

  postgres do
    table "tile_overrides"
    repo Yabet.Repo

    references do
      reference :tile, on_delete: :delete
      reference :team, on_delete: :delete, index?: true
      reference :completed_by, on_delete: :nilify
    end
  end

  attributes do
    uuid_primary_key :id
    timestamps()
  end

  relationships do
    belongs_to :tile, Yabet.Bingo.Tile, allow_nil?: false, public?: true

    belongs_to :team, Yabet.Bingo.Team,
      attribute_type: :integer,
      allow_nil?: false,
      public?: true

    belongs_to :completed_by, Yabet.Accounts.User, public?: true
  end

  identities do
    identity :unique_team_per_tile, [:tile_id, :team_id]
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      primary? true
      accept [:tile_id, :team_id]

      # Pressing the button twice, or two admins pressing it at once, is not an
      # error; the first one stands.
      upsert? true
      upsert_identity :unique_team_per_tile
      upsert_fields [:updated_at]

      validate {Yabet.Bingo.Validations.TeamPlaysTile, []}
      change relate_actor(:completed_by, allow_nil?: true)
    end
  end
end
