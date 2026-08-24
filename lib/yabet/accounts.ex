defmodule Yabet.Accounts do
  @moduledoc """
  Admin accounts, their sessions, and the invitations that create them.

  Small on purpose. Players never sign up, because everything player-facing
  happens in Discord, so the only accounts in the system belong to the handful of
  people who run events.

  ## How someone becomes an admin

  There is no register page, and no action that would serve one. An existing admin
  issues an invitation, sends the link, and the recipient redeems it:

      {:ok, invitation} = Yabet.Accounts.issue_invitation(%{note: "for Simon"}, actor: admin)
      url = YabetWeb.Endpoint.url() <> "/invite/" <> invitation.__metadata__.token

      {:ok, user} =
        Yabet.Accounts.accept_invitation(%{
          username: "simon",
          invitation_token: token,
          password: "...",
          password_confirmation: "..."
        })

  `invitation.__metadata__.token` is the only time the raw token is readable; the
  table stores a hash. See `Yabet.Accounts.Invitation`.

  ## No email

  The app sends no mail, so there is no password reset and no confirmation step.
  An admin who forgets their password gets a new invitation from another admin.
  That is also why `Yabet.Accounts.User` has no email attribute -- there would be
  nothing to do with one.
  """

  use Ash.Domain, otp_app: :yabet

  resources do
    resource Yabet.Accounts.User do
      define :get_user, action: :read, get_by: [:id]
      define :list_admins, action: :read
      define :accept_invitation, action: :accept_invitation
      define :bootstrap_admin, action: :bootstrap_admin
      define :change_password, action: :change_password
      define :delete_account, action: :delete_account
    end

    resource Yabet.Accounts.Invitation do
      define :issue_invitation, action: :issue
      define :list_invitations, action: :read
      define :get_invitation, action: :read, get_by: [:id]
      define :list_pending_invitations, action: :pending
      define :revoke_invitation, action: :destroy
      define :invitation_by_token, action: :by_token, args: [:token], not_found_error?: false
    end

    resource Yabet.Accounts.Token
  end

  @doc """
  Checks a username and password, and returns the admin with a session token.

  Goes through `AshAuthentication.Strategy.action/3` rather than calling the
  action directly, which matters twice over:

    * It marks the call as an authentication interaction, so the read policy on
      `Yabet.Accounts.User` lets it through. Called directly, the policy sees no
      actor, filters the query to nothing, and every sign-in fails with
      "query returned no users" no matter how right the password was.
    * It mints the session token and puts it in `user.__metadata__.token`, which
      is what `AshAuthentication.Plug.Helpers.store_in_session/2` reads. Without
      it the sign-in appears to succeed and then the session holds nothing.

  Returns `{:error, reason}` for both an unknown username and a wrong password;
  the caller should not distinguish them to whoever is asking.
  """
  @spec sign_in(String.t(), String.t()) :: {:ok, Ash.Resource.record()} | {:error, term()}
  def sign_in(username, password) when is_binary(username) and is_binary(password) do
    Yabet.Accounts.User
    |> AshAuthentication.Info.strategy!(:password)
    |> AshAuthentication.Strategy.action(:sign_in, %{
      username: username,
      password: password
    })
  end

  def sign_in(_username, _password), do: {:error, :invalid_credentials}

  @doc """
  How many admin accounts exist.

  Deliberately unauthorized: `Yabet.Accounts.Changes.RefuseLastAdmin` needs it
  while deciding whether a deletion is allowed, and the seed script needs it
  before there is any actor at all.
  """
  @spec admin_count() :: non_neg_integer()
  def admin_count, do: Yabet.Accounts.User.count!()
end
