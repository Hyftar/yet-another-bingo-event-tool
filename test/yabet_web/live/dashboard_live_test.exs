defmodule YabetWeb.DashboardLiveTest do
  use YabetWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Yabet.AccountsFixtures

  # These pages are behind authentication, so every test needs a session.
  setup %{conn: conn} do
    %{conn: sign_in(conn, bootstrap_admin())}
  end

  # TODO: these assert against `YabetWeb.PlaceholderData`. Once `Yabet.Bingo` has
  # resources, set up real events here instead and drop the placeholder module.
  test "lists running events and calls out the ones awaiting review", %{conn: conn} do
    {:ok, _live, html} = live(conn, ~p"/app")

    assert html =~ "Needs review"
    assert html =~ "Summer Chaos Bingo"
    assert html =~ "submissions to review"
  end

  test "links through to an event", %{conn: conn} do
    {:ok, live, _html} = live(conn, ~p"/app")

    live |> element("#needs-review a", "Summer Chaos Bingo") |> render_click()

    assert_redirect(live, ~p"/app/events/1")
  end
end
