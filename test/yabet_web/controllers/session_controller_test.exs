defmodule YabetWeb.SessionControllerTest do
  use YabetWeb.ConnCase, async: true

  test "the sign-in page says authentication is still a placeholder", %{conn: conn} do
    conn = get(conn, ~p"/log-in")

    assert html_response(conn, 200) =~ "Authentication is not wired up yet."
  end

  test "signing out sends you back to the landing page", %{conn: conn} do
    conn = delete(conn, ~p"/log-out")

    assert redirected_to(conn) == ~p"/"
  end
end
