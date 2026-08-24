defmodule Yabet.AccountsFixtures do
  @moduledoc """
  Fixtures for admin accounts.

  The first admin has to come from `:bootstrap_admin`, since every other route
  into the users table needs an invitation and an invitation needs an admin to
  issue it.
  """

  alias Yabet.Accounts

  @password "correcthorsebattery"

  def valid_password, do: @password

  @doc "The first admin on an empty database."
  def bootstrap_admin(attrs \\ %{}) do
    attrs = Map.merge(%{username: "root", password: @password}, attrs)
    Accounts.bootstrap_admin!(attrs, authorize?: false)
  end

  @doc """
  Another admin, created the way real ones are: invited, then redeemed.

  Goes the long way round on purpose, so the fixture exercises the same path
  production does.
  """
  def invited_admin(inviter, attrs \\ %{}) do
    username = Map.get(attrs, :username, "admin#{System.unique_integer([:positive])}")
    password = Map.get(attrs, :password, @password)

    {:ok, invitation} = Accounts.issue_invitation(%{}, actor: inviter)

    Accounts.accept_invitation!(
      %{
        username: username,
        invitation_token: invitation.__metadata__.token,
        password: password,
        password_confirmation: password
      },
      authorize?: false
    )
  end

  @doc """
  Puts `admin` into the connection's session, as signing in would.

  Signs in for real rather than writing the session key by hand. It has to:
  `require_token_presence_for_authentication?` means the session holds a token,
  and only the sign-in strategy mints one -- a user straight from a fixture has no
  `__metadata__.token` for `store_in_session/2` to find.
  """
  def sign_in(conn, admin, password \\ @password) do
    {:ok, signed_in} = Accounts.sign_in(to_string(admin.username), password)

    conn
    |> Plug.Test.init_test_session(%{})
    |> AshAuthentication.Plug.Helpers.store_in_session(signed_in)
  end

  @doc "An unredeemed invitation, plus its raw token."
  def invitation(inviter, attrs \\ %{}) do
    {:ok, invitation} = Accounts.issue_invitation(attrs, actor: inviter)
    {invitation, invitation.__metadata__.token}
  end
end
