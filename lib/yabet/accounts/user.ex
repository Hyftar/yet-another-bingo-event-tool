defmodule Yabet.Accounts.User do
  @moduledoc """
  An admin account.

  Deliberately the whole of the identity model. Players never sign up: everything
  player-facing happens in Discord, so the only accounts here belong to the
  handful of people who run events.

  ## No email, anywhere

  There is no email attribute and there never should be, because the app sends no
  mail. That rules out the two things password auth normally leans on email for:

    * **Password reset.** No `resettable` block, so the strategy generates no
      reset actions. An admin who forgets their password gets a fresh invite from
      another admin, or has one issued from the console.
    * **Confirmation.** No confirmation add-on. An account is usable the moment it
      is created, which is safe here because the only way to create one is to
      redeem an invitation from an existing admin.

  ## Invite-only

  `registration_enabled? false` removes the strategy's register action outright,
  so there is no code path that creates a user from a public request. Accounts
  come into being exactly one way: `:accept_invitation`, which requires a valid
  unredeemed token. There is no register page because there is nothing for it to
  call.
  """

  use Ash.Resource,
    otp_app: :yabet,
    domain: Yabet.Accounts,
    data_layer: AshPostgres.DataLayer,
    extensions: [AshAuthentication],
    authorizers: [Ash.Policy.Authorizer]

  alias Yabet.Accounts.Invitation

  require Ash.Query

  postgres do
    table "users"
    repo Yabet.Repo
  end

  authentication do
    tokens do
      enabled?(true)
      token_resource(Yabet.Accounts.Token)
      signing_secret(Yabet.Secrets)
      store_all_tokens?(true)
      require_token_presence_for_authentication?(true)
    end

    strategies do
      password :password do
        identity_field(:username)

        # No public sign-up. Users are only ever created by redeeming an
        # invitation; see `:accept_invitation` below.
        registration_enabled?(false)

        # Both belong to email-based flows the app cannot support.
        confirmation_required?(false)
      end
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :username, :ci_string do
      allow_nil? false
      constraints min_length: 3, max_length: 30, match: ~r/^[a-zA-Z0-9_.-]+$/
      description "Case-insensitive (citext), so \"Admin\" and \"admin\" are the same account."
      public? true
    end

    attribute :hashed_password, :string do
      allow_nil? false
      sensitive? true
    end

    timestamps()
  end

  relationships do
    has_many :invitations_sent, Invitation do
      destination_attribute :created_by_id
      public? true
    end
  end

  identities do
    identity :unique_username, [:username]
  end

  actions do
    defaults [:read]

    read :sign_in_with_password do
      description "Provided by the password strategy; declared so the code interface can name it."
      argument :username, :ci_string, allow_nil?: false
      argument :password, :string, allow_nil?: false, sensitive?: true
      prepare AshAuthentication.Strategy.Password.SignInPreparation
      get? true
    end

    create :accept_invitation do
      description """
      The only way an account comes into existence.

      Takes the raw invitation token, not an id: the token is what the recipient
      has, and the invitation is looked up by its hash.
      """

      accept [:username]

      argument :invitation_token, :string, allow_nil?: false, sensitive?: true
      argument :password, :string, allow_nil?: false, sensitive?: true
      argument :password_confirmation, :string, allow_nil?: false, sensitive?: true

      change {Yabet.Accounts.Changes.RedeemInvitation, []}
      change {Yabet.Accounts.Changes.HashPassword, []}
    end

    create :bootstrap_admin do
      description """
      Creates the very first admin, and only the very first.

      Exists for `priv/repo/seeds.exs`, which has to produce a usable login on an
      empty database. It skips the two things every other account creation
      insists on -- an invitation, and a password of at least 8 characters --
      because the seeded credential is deliberately the published
      `admin`/`admin`.

      `Yabet.Accounts.Changes.RefuseUnlessNoAdmins` is what keeps that honest: the
      action refuses outright once any account exists, so it cannot be used to
      slip a weak admin into a live system.
      """

      accept [:username]

      argument :password, :string, allow_nil?: false, sensitive?: true
      argument :password_confirmation, :string, allow_nil?: true, sensitive?: true

      change {Yabet.Accounts.Changes.RefuseUnlessNoAdmins, []}

      change fn changeset, _context ->
        # Confirmation is meaningless for a scripted seed, so mirror the password
        # into it and let the shared hashing change do the rest.
        password = Ash.Changeset.get_argument(changeset, :password)
        Ash.Changeset.set_argument(changeset, :password_confirmation, password)
      end

      change {Yabet.Accounts.Changes.HashPassword, [min_length: 1]}
    end

    update :change_password do
      require_atomic? false

      argument :current_password, :string, allow_nil?: false, sensitive?: true
      argument :password, :string, allow_nil?: false, sensitive?: true
      argument :password_confirmation, :string, allow_nil?: false, sensitive?: true

      validate {Yabet.Accounts.Validations.CurrentPassword, []}
      change {Yabet.Accounts.Changes.HashPassword, []}
    end

    destroy :delete_account do
      description """
      An admin deleting their own account.

      Refuses if they are the last one, because there would then be no way for
      anyone to sign in and issue an invitation -- the app would be locked shut
      with no recovery short of the console.
      """

      require_atomic? false
      change {Yabet.Accounts.Changes.RefuseLastAdmin, []}
    end
  end

  policies do
    # The strategy's own actions authenticate the caller; they cannot require an
    # already-authenticated actor.
    bypass AshAuthentication.Checks.AshAuthenticationInteraction do
      authorize_if always()
    end

    policy action(:accept_invitation) do
      description "Anyone holding a valid invitation token, by definition not yet signed in."
      authorize_if always()
    end

    policy action(:bootstrap_admin) do
      description """
      Guarded by there being no accounts rather than by an actor, since on an empty
      database there is nobody who could be one.
      """

      authorize_if always()
    end

    policy action_type(:read) do
      description "Admins can see each other, so the admins page can list them."
      authorize_if actor_present()
    end

    policy action(:change_password) do
      authorize_if expr(id == ^actor(:id))
    end

    policy action(:delete_account) do
      description "Your own account only. Admins do not remove each other."
      authorize_if expr(id == ^actor(:id))
    end
  end

  @doc "How many admin accounts exist. Used to guard the last one."
  def count!(opts \\ []) do
    Ash.count!(__MODULE__, Keyword.put_new(opts, :authorize?, false))
  end
end
