defmodule Yabet.Bingo.PastRegistration do
  @moduledoc """
  An OSRS account that a Discord user had registered for an event, and no longer has.

  Unregistering deletes the `Yabet.Bingo.ParticipantAccount`, since that is what
  frees the account for somebody else. This is what remains of it, so that
  `Yabet.Bingo.PlayerDirectory` can still tell who has played on what. Written by
  `Yabet.Bingo.Changes.RememberRegistration`, never by hand.

  The Discord user is copied rather than read through the participant, which a merge
  can delete.
  """

  use Ash.Resource,
    otp_app: :yabet,
    domain: Yabet.Bingo,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "past_registrations"
    repo Yabet.Repo

    references do
      reference :event, on_delete: :delete, index?: true
      reference :account, on_delete: :restrict, index?: true
    end

    custom_indexes do
      index [:discord_user_id]
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :discord_user_id, :string,
      allow_nil?: false,
      constraints: [max_length: 32],
      public?: true

    attribute :discord_username, :string, constraints: [max_length: 64], public?: true
    attribute :registered_at, :utc_datetime_usec, allow_nil?: false, public?: true

    attribute :removed_at, :utc_datetime_usec,
      allow_nil?: false,
      default: &DateTime.utc_now/0,
      public?: true
  end

  relationships do
    belongs_to :event, Yabet.Bingo.Event, allow_nil?: false, public?: true

    belongs_to :account, Yabet.Osrs.Account do
      source_attribute :osrs_account_id
      allow_nil? false
      public? true
    end
  end

  actions do
    defaults [:read]

    create :remember do
      primary? true

      accept [
        :event_id,
        :osrs_account_id,
        :discord_user_id,
        :discord_username,
        :registered_at,
        :removed_at
      ]
    end
  end
end
