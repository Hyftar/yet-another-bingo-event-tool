defmodule YabetWeb.SessionController do
  @moduledoc """
  Placeholder sign-in / sign-out.

  TODO: delete this controller. `ash_authentication_phoenix` provides
  `sign_in_route/1`, `sign_out_route/1` and `reset_route/1`, which render and
  handle the real forms. See `Yabet.Accounts` for what has to exist first.
  """

  use YabetWeb, :controller

  def new(conn, _params) do
    render(conn, :login, page_title: dgettext("auth", "Admin sign in"))
  end

  def delete(conn, _params) do
    # TODO: clear the session and revoke the token once sessions are real.
    conn
    |> put_flash(:info, dgettext("auth", "Signed out."))
    |> redirect(to: ~p"/")
  end
end
