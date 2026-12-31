defmodule Yabet.Bingo.Requirement do
  @moduledoc """
  One node of what it takes to complete a tile: a group, or one of two goals.

    * `:group` holds other requirements and is met according to its `operator`:
      `:and` needs all of them, `:or` any one, `:count` at least
      `required_count` different ones, and `:total` at least `required_count`
      with duplicates counted.
    * `:item` is met by approved submissions adding up to `quantity`.
    * `:metric` is met by the team's combined gains in a Wise Old Man metric
      reaching `target`.

  One table rather than one per kind, because siblings of different kinds are
  ordered against each other and dragged between the same groups. A check
  constraint holds each kind to its own columns.

  `Yabet.Bingo.Progress` evaluates the tree and `Yabet.Bingo.MoveRequirement`
  rearranges it.
  """

  use Ash.Resource,
    otp_app: :yabet,
    domain: Yabet.Bingo,
    data_layer: AshPostgres.DataLayer,
    notifiers: [Yabet.Bingo.BoardNotifier]

  alias Yabet.Bingo.Changes.AppendToParent

  postgres do
    table "tile_requirements"
    repo Yabet.Repo

    references do
      reference :tile, on_delete: :delete, index?: true
      reference :parent, on_delete: :delete, index?: true
      reference :item, on_delete: :restrict
    end

    custom_indexes do
      index [:tile_id],
        unique: true,
        where: "parent_id IS NULL",
        name: "tile_requirements_one_root_per_tile"
    end

    check_constraints do
      check_constraint :kind, "tile_requirements_shape",
        message: "is missing something, or has fields of another kind",
        check: """
        (kind = 'group' AND operator IS NOT NULL AND item_id IS NULL AND metric IS NULL)
        OR (kind = 'item' AND parent_id IS NOT NULL AND item_id IS NOT NULL
            AND quantity IS NOT NULL AND operator IS NULL AND metric IS NULL)
        OR (kind = 'metric' AND parent_id IS NOT NULL AND metric IS NOT NULL
            AND target IS NOT NULL AND operator IS NULL AND item_id IS NULL)
        """
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :kind, :atom do
      allow_nil? false
      constraints one_of: [:group, :item, :metric]
      public? true
    end

    attribute :position, :integer do
      allow_nil? false
      default 0
      description "Order among siblings."
      public? true
    end

    attribute :operator, :atom, constraints: [one_of: [:and, :or, :count, :total]], public?: true

    attribute :required_count, :integer do
      constraints min: 1

      description "How many a `:count` or `:total` group needs. Kept, unused, under other operators."

      public? true
    end

    attribute :quantity, :integer, constraints: [min: 1], public?: true
    attribute :metric, :string, public?: true
    attribute :target, :integer, constraints: [min: 1], public?: true

    timestamps()
  end

  relationships do
    belongs_to :tile, Yabet.Bingo.Tile, allow_nil?: false, public?: true
    belongs_to :parent, __MODULE__, public?: true
    belongs_to :item, Yabet.Osrs.Item, public?: true
    has_many :submissions, Yabet.Bingo.Submission, public?: true
  end

  actions do
    defaults [:read]

    create :create_root do
      accept [:tile_id]
      change set_attribute(:kind, :group)
      change set_attribute(:operator, :and)
      change set_attribute(:required_count, 1)
    end

    create :add_group do
      accept [:parent_id, :operator, :required_count]
      change set_attribute(:kind, :group)
      change set_new_attribute(:operator, :and)
      change set_new_attribute(:required_count, 1)
      change {AppendToParent, []}
    end

    create :add_item do
      accept [:parent_id, :item_id, :quantity]
      validate present(:item_id)
      change set_attribute(:kind, :item)
      change set_new_attribute(:quantity, 1)
      change {AppendToParent, []}
    end

    create :add_metric do
      accept [:parent_id, :metric, :target]
      validate present([:metric, :target])
      change set_attribute(:kind, :metric)
      change {AppendToParent, []}
    end

    create :restore do
      description "Puts back a removed one. Only `Yabet.Bingo.RemovedRequirement` should use this."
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

    update :configure do
      description "Changes the settings of a requirement, whichever kind it is."
      primary? true
      accept [:operator, :required_count, :quantity, :metric, :target]
      require_atomic? false
    end

    update :place do
      description "Sets where it sits. Only `Yabet.Bingo.MoveRequirement` should use this."
      accept [:parent_id, :position]
      require_atomic? false
    end

    destroy :remove do
      description "Deletes it and everything nested in it."
      primary? true
      require_atomic? false
      validate present(:parent_id), message: "the tile's own group cannot be removed"
      validate {Yabet.Bingo.Validations.NothingApproved, []}
    end
  end

  validations do
    validate attribute_in(:metric, Yabet.Osrs.Metric.all()) do
      where present(:metric)
      message "is not a metric Wise Old Man tracks"
    end
  end
end
