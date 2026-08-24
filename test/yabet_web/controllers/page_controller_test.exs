defmodule YabetWeb.PageControllerTest do
  use YabetWeb.ConnCase, async: true

  test "the landing page explains how an event runs", %{conn: conn} do
    conn = get(conn, ~p"/")
    body = html_response(conn, 200)

    assert body =~ "Run your bingo entirely from Discord"
    assert body =~ "Only event organisers need an account."
    assert body =~ "How it works"
  end
end
