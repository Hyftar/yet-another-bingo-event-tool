defmodule YabetWeb.HealthControllerTest do
  use YabetWeb.ConnCase, async: true

  test "reports ok when the database is reachable", %{conn: conn} do
    conn = get(conn, ~p"/health")

    assert response(conn, 200) == "ok"
    assert response_content_type(conn, :text) =~ "text/plain"
  end

  test "needs no session, and issues none", %{conn: conn} do
    conn = get(conn, ~p"/health")

    assert conn.status == 200
    assert get_resp_header(conn, "set-cookie") == []
  end

  test "is reachable while signed out and does not redirect", %{conn: conn} do
    conn = get(conn, ~p"/health")

    refute conn.status in 300..399
  end
end
