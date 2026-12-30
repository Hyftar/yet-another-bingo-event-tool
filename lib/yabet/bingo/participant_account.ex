defmodule Yabet.Bingo.ParticipantAccount do
  @moduledoc """
  Which OSRS accounts a participant registered for an event.

  This is where the multi-account rule is enforced. Two things have to be true and
  both are guaranteed by the database rather than by application code:

    * An OSRS account plays for at most one participant per event. That is the
      `unique_account_per_event` identity, and it is the reason `event_id` is
      denormalized onto this table rather than read through the participant.
    * `event_id` cannot drift from the participant's own. A composite foreign key
      `(participant_id, event_id) -> participants (id, event_id)` makes a
      mismatched pair unrepresentable, which is stronger than any validation.

  How many accounts a participant may register comes from
  `Yabet.Bingo.Event.max_accounts_per_participant` and is checked by
  `Yabet.Bingo.Changes.EnforceAccountCap`. An admin merge bypasses it on purpose.
  """

  use Ash.Resource,
    otp_app: :yabet,
    domain: Yabet.Bingo,
    data_layer: AshPostgres.DataLayer,
    notifiers: [Yabet.Bingo.RosterNotifier, Yabet.Bingo.CompetitionNotifier]

  postgres do
    table "participant_accounts"
    repo Yabet.Repo

    references do
      reference :event, on_delete: :delete, index?: true
      reference :participant, on_delete: :delete, index?: true
      # Accounts are shared across events and outlive them, so deleting one out
      # from under a registration should fail rather than cascade.
      reference :account, on_delete: :restrict, index?: true
    end

    custom_statements do
      statement :participant_accounts_participant_event_fk do
        after_tables ["participants"]

        up """
        ALTER TABLE participant_accounts
        ADD CONSTRAINT participant_accounts_participant_event_fkey
        FOREIGN KEY (participant_id, event_id)
        REFERENCES participants (id, event_id)
        ON DELETE CASCADE
        """

        down """
        ALTER TABLE participant_accounts
        DROP CONSTRAINT participant_accounts_participant_event_fkey
        """
      end
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :registered_at, :utc_datetime_usec do
      allow_nil? false
      default &DateTime.utc_now/0
      public? true
    end

    timestamps()
  end

  relationships do
    belongs_to :event, Yabet.Bingo.Event do
      source_attribute :event_id
      attribute_type :uuid
      allow_nil? false
      public? true
    end

    belongs_to :participant, Yabet.Bingo.Participant do
      source_attribute :participant_id
      attribute_type :uuid
      allow_nil? false
      public? true
    end

    belongs_to :account, Yabet.Osrs.Account do
      source_attribute :osrs_account_id
      attribute_type :uuid
      allow_nil? false
      public? true
    end
  end

  identities do
    identity :unique_account_per_event, [:event_id, :osrs_account_id] do
      message "is already registered to another participant in this event"
    end

    identity :unique_account_per_participant, [:participant_id, :osrs_account_id] do
      message "is already registered to this participant"
    end
  end

  actions do
    defaults [:read]

    destroy :destroy do
      primary? true
      require_atomic? false
      change {Yabet.Bingo.Changes.RememberRegistration, []}
    end

    create :register do
      # Ash's default-create flag, unrelated to the account-primacy notion that
      # used to live on this resource.
      primary? true
      description "Registers an account for a participant, respecting the event's account cap."

      accept [:participant_id, :osrs_account_id, :registered_at]

      # Derives `event_id`, locks the participant and checks the cap, all in one
      # hook. See the module for why those belong together.
      change {Yabet.Bingo.Changes.EnforceAccountCap, []}
    end

    create :adopt do
      description """
      Moves an existing registration onto another participant during a merge.

      Skips the cap check: merging is an admin action and the whole point is to
      end up with every account the human actually owns.
      """

      accept [:participant_id, :osrs_account_id, :registered_at]
      change {Yabet.Bingo.Changes.SetEventFromParticipant, []}
    end

    read :for_participant do
      argument :participant_id, :uuid, allow_nil?: false
      filter expr(participant_id == ^arg(:participant_id))
      prepare build(sort: [registered_at: :asc])
    end

    read :for_event do
      argument :event_id, :uuid, allow_nil?: false
      filter expr(event_id == ^arg(:event_id))
    end
  end
end
