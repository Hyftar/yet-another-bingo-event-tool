defmodule Yabet.Accounts.Invitation do
  @moduledoc """
  A one-time link that lets one new admin create an account.

  This is the only way an account comes into being, since the app is invite-only
  and has no register page.

  ## The token is stored hashed

  The column holds a SHA-256 of the token, never the token itself. Whoever
  generated the invite sees the raw value exactly once, in the response; after
  that it exists only in the recipient's link. A leaked database dump therefore
  yields no usable invitations.

  SHA-256 rather than bcrypt on purpose. Bcrypt's cost exists to slow down
  guessing at low-entropy secrets like passwords; these tokens are 32 random
  bytes, so brute force is not on the table and a fast digest is what lets the
  lookup be a plain indexed equality check.

  ## Single use, without a race

  `Yabet.Accounts.Changes.RedeemInvitation` spends the invitation with one
  conditional statement:

      UPDATE invitations SET accepted_at = now()
      WHERE token_hash = $1 AND accepted_at IS NULL AND expires_at > now()
      RETURNING ...

  Postgres evaluates that `WHERE` while holding the row lock, so two requests
  arriving with the same token cannot both match: one updates the row, the other
  affects nothing and is told the invitation is spent.

  It has to be expressed as a query filter rather than as a `filter` on the
  `:redeem` action. An action filter is applied when Ash *loads* the record for an
  update; hand it a record you already have and the condition never reaches the
  `UPDATE`, so a second redemption of an accepted invitation succeeds. That is
  exactly the bug this shape avoids, and it is invisible in the DSL -- the action
  reads as though it were guarded either way.
  """

  use Ash.Resource,
    otp_app: :yabet,
    domain: Yabet.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  require Ash.Query

  @token_bytes 32

  postgres do
    table "invitations"
    repo Yabet.Repo

    references do
      # Keep the invitation if its author deletes their account: it is a record of
      # who let someone in, and losing it on cleanup would erase that.
      reference :created_by, on_delete: :nilify, index?: true
      reference :accepted_by, on_delete: :nilify, index?: true
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :token_hash, :string do
      allow_nil? false
      description "SHA-256 of the raw token, hex encoded. The raw token is never stored."
      sensitive? true
    end

    attribute :expires_at, :utc_datetime_usec do
      allow_nil? false
      description "Unredeemed invitations stop working after this. Seven days out by default."
      public? true
    end

    attribute :accepted_at, :utc_datetime_usec do
      description "Set exactly once, by `:redeem`. Non-nil means the link is spent."
      public? true
    end

    attribute :note, :string do
      constraints max_length: 100
      description "Free text so an admin can remember who a pending invite was for."
      public? true
    end

    timestamps()
  end

  relationships do
    belongs_to :created_by, Yabet.Accounts.User do
      source_attribute :created_by_id
      attribute_type :uuid
      public? true
    end

    belongs_to :accepted_by, Yabet.Accounts.User do
      source_attribute :accepted_by_id
      attribute_type :uuid
      public? true
    end
  end

  identities do
    identity :unique_token_hash, [:token_hash]
  end

  calculations do
    calculate :pending?,
              :boolean,
              expr(is_nil(accepted_at) and expires_at > now()),
              description: "Still redeemable: neither used nor expired."

    calculate :expired?, :boolean, expr(is_nil(accepted_at) and expires_at <= now())
  end

  actions do
    defaults [:read, :destroy]

    create :issue do
      description """
      Mints an invitation and returns the raw token in metadata under `:token`.

      That is the only time the raw token is available, so the caller has to build
      the link from it there and then.
      """

      accept [:note]

      argument :lifetime_days, :integer do
        allow_nil? false
        default 7
        constraints min: 1, max: 90
      end

      change {Yabet.Accounts.Changes.GenerateInvitationToken, []}
      change relate_actor(:created_by, allow_nil?: true)
    end

    update :redeem do
      description """
      Stamps `accepted_at`, marking the invitation spent.

      Deliberately carries no condition of its own. What makes it single-use is
      the query `Yabet.Accounts.Changes.RedeemInvitation` runs it through, which
      puts `accepted_at IS NULL` in the `UPDATE`'s `WHERE`. See the moduledoc for
      why an action `filter` here would not do the job.
      """

      accept []
      change set_attribute(:accepted_at, &DateTime.utc_now/0)
    end

    update :record_acceptance do
      description """
      Notes which account redeemed the invitation.

      Separate from `:redeem` because the user does not exist yet when the
      invitation is spent -- the redemption has to happen first so a losing racer
      never gets as far as creating one.
      """

      accept []
      require_atomic? false
      argument :accepted_by_id, :uuid, allow_nil?: false
      change set_attribute(:accepted_by_id, arg(:accepted_by_id))
    end

    read :by_token do
      description "Looks an invitation up from the raw token, by hashing it first."
      argument :token, :string, allow_nil?: false, sensitive?: true
      get? true

      prepare {Yabet.Accounts.Preparations.HashTokenArg, []}
      filter expr(token_hash == ^arg(:token))
    end

    read :pending do
      description "Invitations that could still be redeemed, newest first."
      filter expr(is_nil(accepted_at) and expires_at > now())
      prepare build(sort: [inserted_at: :desc])
    end
  end

  policies do
    bypass AshAuthentication.Checks.AshAuthenticationInteraction do
      authorize_if always()
    end

    policy action(:by_token) do
      description "The recipient is not signed in yet; the token itself is the credential."
      authorize_if always()
    end

    policy action([:redeem, :record_acceptance]) do
      description "Part of accepting an invitation, which happens before there is an actor."
      authorize_if always()
    end

    policy action_type([:read, :create, :destroy]) do
      description "Only an admin can issue, list or revoke invitations."
      authorize_if actor_present()
    end
  end

  @doc "How many random bytes a token carries."
  def token_bytes, do: @token_bytes

  @doc """
  Hashes a raw token the way `token_hash` stores it.

  Public so `:by_token` and the token generator agree on one definition.
  """
  @spec hash_token(String.t()) :: String.t()
  def hash_token(token) when is_binary(token) do
    :crypto.hash(:sha256, token) |> Base.encode16(case: :lower)
  end
end
