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
    starts_at = DateTime.add(DateTime.utc_now(), 1, :day)
    event(%{name: "Autumn Raids", status: :open, starts_at: starts_at})
    event(%{name: "Just Started", status: :open})

    {:ok, live, _html} = live(conn, ~p"/app")

    assert live |> element("#running") |> render() =~ "Wilderness Week"
    assert live |> element("#running") |> render() =~ "Just Started"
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
  # included, so the events table is never actually empty here.
  test "puts events with something to review on top, however old", %{conn: conn} do
    old = event(%{name: "Old Bingo", starts_at: ~U[2020-01-01 00:00:00.000000Z]})
    for n <- 1..3, do: event(%{name: "Newer #{n}"})
    player = participant(old)

    {:ok, live, _html} = live(conn, ~p"/app")
    refute has_element?(live, "#needs-review", "Old Bingo")

    submission(player)
    assert has_element?(live, "#needs-review", "Old Bingo")
    assert has_element?(live, "#needs-review", "1 submission to review")
  end

  test "says so when there is nothing waiting on review", %{conn: conn} do
    event(%{name: "Wilderness Week", status: :running})

    {:ok, live, _html} = live(conn, ~p"/app")

    assert live |> element("#needs-review") |> render() =~ "Every submission has been reviewed"
  end

  test "files an event past its end date under finished", %{conn: conn} do
    ends_at = DateTime.add(DateTime.utc_now(), -1, :hour)
    event(%{name: "Forgotten Bingo", status: :running, ends_at: ends_at})

    {:ok, live, _html} = live(conn, ~p"/app")

    assert has_element?(live, "#finished", "Forgotten Bingo")
    refute has_element?(live, "#running", "Forgotten Bingo")
  end

  test "shows every live event, however many there are", %{conn: conn} do
    for n <- 1..5, do: event(%{name: "Bingo number #{n}"})

    {:ok, live, _html} = live(conn, ~p"/app")
    for n <- 1..5, do: assert(has_element?(live, "#running", "Bingo number #{n}"))
  end
end
