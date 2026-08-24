defmodule YabetWeb.AdminAuthTest do
  # Not async: it flips application env that every other request reads.
  use YabetWeb.ConnCase, async: false

  setup do
    Application.put_env(:yabet, :placeholder_admin_auth, false)
    on_exit(fn -> Application.put_env(:yabet, :placeholder_admin_auth, true) end)
  end

  test "with the placeholder disabled, admin routes are refused", %{conn: conn} do
    conn = get(conn, ~p"/app")

    assert redirected_to(conn) == ~p"/log-in"
    assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "not available yet"
  end

  test "with the placeholder disabled, the review queue is refused too", %{conn: conn} do
    assert redirected_to(get(conn, ~p"/app/submissions")) == ~p"/log-in"
  end

  test "the landing page stays public", %{conn: conn} do
    assert html_response(get(conn, ~p"/"), 200) =~ "Run your bingo entirely from Discord"
  end
end
