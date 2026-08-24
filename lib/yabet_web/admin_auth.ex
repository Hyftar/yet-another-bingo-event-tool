defmodule YabetWeb.AdminAuth do
  @moduledoc """
  Placeholder authentication for the admin side of the app.

  There is no account resource yet, so there is nothing real to authenticate
  against. Rather than leave the admin pages unreachable, this module fakes a
  signed-in admin -- but only when `:placeholder_admin_auth` is set, which
  `config/dev.exs` and `config/test.exs` do and no other environment does. With
  the flag off (that is, in production) every admin route is refused.

  TODO: delete this module. Once `Yabet.Accounts.User` exists, add
  `:ash_authentication_phoenix` and replace:

    * `fetch_current_admin/2` with `AshAuthentication.Phoenix.Plug.load_from_session/2`
    * `require_admin/2` with a plug that redirects to the sign-in page
    * `on_mount/4` with `AshAuthentication.Phoenix.LiveSession.on_mount/4`

  and drop `:placeholder_admin_auth` from every config file.
  """

  use YabetWeb, :verified_routes

  use Gettext, backend: YabetWeb.Gettext

  import Phoenix.Controller, only: [put_flash: 3, redirect: 2]
  import Plug.Conn

  alias Phoenix.Component
  alias Phoenix.LiveView

  @placeholder_admin %{id: "placeholder-admin", email: "admin@example.com"}

  @doc """
  Assigns `:current_admin` on the conn.

  Real implementation reads the session and loads the account; this one hands
  back a fixed map when the placeholder flag is on, and `nil` otherwise.
  """
  def fetch_current_admin(conn, _opts) do
    assign(conn, :current_admin, placeholder_admin())
  end

  @doc """
  Refuses the request unless an admin is signed in.

  Must run after `fetch_current_admin/2`.
  """
  def require_admin(conn, _opts) do
    if conn.assigns[:current_admin] do
      conn
    else
      conn
      |> put_flash(:error, dgettext("auth", "Admin sign-in is not available yet."))
      |> redirect(to: ~p"/log-in")
      |> halt()
    end
  end

  @doc """
  LiveView equivalent of the two plugs above.

  Use as `on_mount {YabetWeb.AdminAuth, :require_admin}` in a `live_session`.
  """
  def on_mount(:require_admin, _params, _session, socket) do
    case placeholder_admin() do
      nil ->
        {:halt,
         socket
         |> LiveView.put_flash(:error, dgettext("auth", "Admin sign-in is not available yet."))
         |> LiveView.redirect(to: ~p"/log-in")}

      admin ->
        {:cont, Component.assign(socket, :current_admin, admin)}
    end
  end

  # Returns the fake admin, or nil when the placeholder is disabled. Read at
  # runtime rather than compile time so `config/test.exs` can flip it per run.
  defp placeholder_admin do
    if Application.get_env(:yabet, :placeholder_admin_auth, false) do
      @placeholder_admin
    end
  end
end
