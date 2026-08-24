defmodule YabetWeb.SessionController do
  @moduledoc """
  Signing an admin in and out.

  A plain controller rather than a LiveView. Setting a session cookie needs a real
  HTTP response, and a LiveView would have to redirect through one anyway.
  """

  use YabetWeb, :controller

  alias Yabet.Accounts
  alias YabetWeb.AdminAuth

  def new(conn, _params) do
    render(conn, :new, page_title: dgettext("auth", "Sign in"), error: nil, username: "")
  end

  def create(conn, %{"admin" => %{"username" => username, "password" => password}}) do
    case Accounts.sign_in(username, password) do
      {:ok, user} ->
        AdminAuth.sign_in(conn, user)

      _invalid ->
        conn
        |> put_status(:unauthorized)
        |> render(:new,
          page_title: dgettext("auth", "Sign in"),
          error: dgettext("auth", "Those credentials do not match an account."),
          username: username
        )
    end
  end

  def create(conn, _params) do
    conn
    |> put_status(:unauthorized)
    |> render(:new,
      page_title: dgettext("auth", "Sign in"),
      error: dgettext("auth", "Enter a username and a password."),
      username: ""
    )
  end

  def delete(conn, _params) do
    conn
    |> put_flash(:info, dgettext("auth", "Signed out."))
    |> AdminAuth.sign_out()
  end
end
