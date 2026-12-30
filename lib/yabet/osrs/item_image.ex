defmodule Yabet.Osrs.ItemImage do
  @moduledoc """
  Our copy of an item's icon from the OSRS Wiki.

  Saved the first time something shows it, by `Yabet.Osrs.ImageStore`, which is what
  everything should go through.

  Keyed by file name rather than by item, because items share icons. Its own table so
  that listing items never reads image bytes, and so that an import leaves it alone.
  """

  use Ash.Resource,
    otp_app: :yabet,
    domain: Yabet.Osrs,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "osrs_item_images"
    repo Yabet.Repo
  end

  attributes do
    uuid_primary_key :id

    attribute :file_name, :string do
      allow_nil? false
      description "As `Yabet.Osrs.Item` has it in `image`."
      public? true
    end

    attribute :data, :binary do
      description "Null while there has been nothing but failures."
    end

    attribute :fetched_at, :utc_datetime_usec do
      description "When the wiki last gave it to us, which is what decides when to ask again."
      public? true
    end

    attribute :failed_at, :utc_datetime_usec do
      description "When the wiki last failed to give it to us, even if it has since."
      public? true
    end

    timestamps()
  end

  identities do
    identity :unique_file_name, [:file_name]
  end

  actions do
    defaults [:read]

    create :save do
      primary? true
      accept [:file_name, :data, :fetched_at]
      upsert? true
      upsert_identity :unique_file_name
      upsert_fields [:data, :fetched_at, :updated_at]
    end

    create :save_failure do
      description "Notes that a download failed, leaving any copy there is alone."
      accept [:file_name, :failed_at]
      upsert? true
      upsert_identity :unique_file_name
      upsert_fields [:failed_at, :updated_at]
    end
  end
end
