defmodule YabetWeb.DashboardLiveTest do
  use YabetWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Yabet.AccountsFixtures
  import Yabet.Fixtures

  # These pages are behind authentication, so every test needs a session.
  setup %{conn: conn} do
    %{conn: sign_in(conn, bootstrap_admin())}
  end

  test "groups events by what is happening to them", %{conn: conn} do
    event(%{name: "Wilderness Week", status: :running})
    event(%{name: "Autumn Raids", status: :open})

    {:ok, live, _html} = live(conn, ~p"/app")

    assert live |> element("#running") |> render() =~ "Wilderness Week"
    assert live |> element("#upcoming") |> render() =~ "Autumn Raids"
  end

  test "counts the teams and players entered", %{conn: conn} do
    running = event(%{name: "Wilderness Week", status: :running})
    team(running)
    participant(running)
    participant(running)

    {:ok, live, _html} = live(conn, ~p"/app")
    running_html = live |> element("#running") |> render()

    assert running_html =~ "1 team"
    assert running_html =~ "2 players"
  end

  test "a withdrawn player stops being counted", %{conn: conn} do
    running = event(%{name: "Wilderness Week", status: :running})
    participant = participant(running)
    {:ok, _} = Yabet.Bingo.withdraw_participant(participant)

    {:ok, live, _html} = live(conn, ~p"/app")

    assert live |> element("#running") |> render() =~ "0 players"
  end

  test "links through to an event", %{conn: conn} do
    running = event(%{name: "Wilderness Week", status: :running})

    {:ok, live, _html} = live(conn, ~p"/app")

    live |> element("#running a", "Wilderness Week") |> render_click()

    assert_redirect(live, ~p"/app/events/#{running.id}")
  end

  # Note there is no "no events at all" test. The legacy backfill migration
  # inserts "End of summer bingo" into every database it runs against, test
  # included, so the events table is never actually empty here. The review queue
  # is the one section that is reliably empty, because submissions have no
  # resource behind them yet.
  test "says so when there is nothing waiting on review", %{conn: conn} do
    event(%{name: "Wilderness Week", status: :running})

    {:ok, live, _html} = live(conn, ~p"/app")

    assert live |> element("#needs-review") |> render() =~ "Every submission has been reviewed"
  end
end
