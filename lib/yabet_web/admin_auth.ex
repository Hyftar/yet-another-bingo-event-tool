defmodule YabetWeb.AdminAuth do
  @moduledoc """
  Session handling for the admin side of the app.

  Thin, because `ash_authentication` does the work. `:load_from_session` (from
  `AshAuthentication.Phoenix.Plug`, imported into the router) reads the token out
  of the session, verifies it, checks it has not been revoked and assigns
  `:current_user`. What is left here is the policy on top: which requests are
  allowed through, and where the rejected ones go.

  ## Two layers, both needed

    * `require_admin/2` gates the HTTP request. Without it, someone could load the
      page shell.
    * `on_mount/4` gates the LiveView socket, and gates it again on every
      `live_redirect` inside the session. Without it, an admin whose account was
      deleted mid-session would keep working until they did a full page load.

  `Yabet.Accounts` has no notion of a non-admin user, so "signed in" and "is an
  admin" are the same question.
  """

  use YabetWeb, :verified_routes
  use Gettext, backend: YabetWeb.Gettext

  import Phoenix.Controller, only: [put_flash: 3, redirect: 2]
  import Plug.Conn

  import Yabet.Utils.Wrap

  alias AshAuthentication.Plug.Helpers
  alias Phoenix.Component
  alias Phoenix.LiveView

  @doc """
  Refuses the request unless an admin is signed in.

  Remembers where they were headed, so signing in returns them there rather than
  dumping them on the dashboard.
  """
  def require_admin(conn, _opts) do
    if conn.assigns[:current_user] do
      conn
    else
      conn
      |> put_flash(:error, dgettext("auth", "You have to sign in to see that."))
      |> put_session(:return_to, current_path(conn))
      |> redirect(to: ~p"/log-in")
      |> halt()
    end
  end

  @doc """
  Sends an already signed-in admin away from the sign-in page.

  Otherwise the form offers to log you in as someone else while you are logged in,
  which is only ever a mistake.
  """
  def redirect_if_signed_in(%{assigns: %{current_user: user}} = conn, _opts)
      when not is_nil(user) do
    conn
    |> redirect(to: ~p"/app")
    |> halt()
  end

  def redirect_if_signed_in(conn, _opts), do: conn

  @doc """
  Signs `user` in and sends them where they were going.

  Regenerates the session id first. Without that, a session fixated before
  sign-in stays valid afterwards, which is the whole shape of a session fixation
  attack.
  """
  def sign_in(conn, user) do
    return_to = get_session(conn, :return_to) || ~p"/app"

    conn
    |> configure_session(renew: true)
    |> clear_session()
    |> Helpers.store_in_session(user)
    |> redirect(to: return_to)
  end

  @doc """
  Signs the current admin out.

  Revokes the token as well as dropping the cookie. Dropping the cookie is enough
  for the browser in front of you, but the token stays valid until it expires --
  so a copy captured from a shared machine would still work. Revoking it is what
  makes signing out mean something, and is why `Yabet.Accounts.Token` exists.
  """
  def sign_out(conn) do
    revoke_session_token(conn)

    conn
    |> configure_session(drop: true)
    |> redirect(to: ~p"/")
  end

  defp revoke_session_token(conn) do
    case get_session(conn, "user_token") do
      token when is_binary(token) ->
        AshAuthentication.TokenResource.Actions.revoke(Yabet.Accounts.Token, token)

      _no_token ->
        :ok
    end
  end

  @doc """
  LiveView equivalent of `require_admin/2`.

  Runs after `AshAuthentication.Phoenix.LiveSession`, which is what puts
  `:current_user` on the socket.
  """
  def on_mount(:require_admin, _params, _session, socket) do
    if socket.assigns[:current_user] do
      {:cont, socket}
    else
      socket
      |> LiveView.put_flash(:error, dgettext("auth", "You have to sign in to see that."))
      |> LiveView.redirect(to: ~p"/log-in")
      |> wrap(:halt)
    end
  end

  def on_mount(:assign_current_user, _params, _session, socket) do
    socket
    |> Component.assign_new(:current_user, fn -> nil end)
    |> wrap(:cont)
  end

  defp current_path(%{request_path: path, query_string: ""}), do: path
  defp current_path(%{request_path: path, query_string: query}), do: path <> "?" <> query
end
