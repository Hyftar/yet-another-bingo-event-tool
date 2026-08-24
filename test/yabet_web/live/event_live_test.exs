defmodule YabetWeb.EventLiveTest do
  use YabetWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Yabet.AccountsFixtures

  # These pages are behind authentication, so every test needs a session.
  setup %{conn: conn} do
    %{conn: sign_in(conn, bootstrap_admin())}
  end

  test "shows the event, its status and the board tab", %{conn: conn} do
    {:ok, _live, html} = live(conn, ~p"/app/events/1")

    assert html =~ "Summer Chaos Bingo"
    assert html =~ "Running"
    assert html =~ "Board editor"
  end

  test "switching tabs swaps the panel", %{conn: conn} do
    {:ok, live, _html} = live(conn, ~p"/app/events/1")

    assert live |> element("button", "Settings") |> render_click() =~ "Wise Old Man"
  end

  test "an unknown event sends you back to the dashboard", %{conn: conn} do
    assert {:error, {:live_redirect, %{to: "/app"}}} = live(conn, ~p"/app/events/nope")
  end
end
