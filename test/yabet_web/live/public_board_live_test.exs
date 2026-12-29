defmodule YabetWeb.PublicBoardLiveTest do
  use YabetWeb.ConnCase, async: true

  alias Yabet.Bingo

  import Phoenix.LiveViewTest
  import Yabet.AccountsFixtures
  import Yabet.Fixtures

  defp progress(live, team, tile) do
    index = tile.row * 3 + tile.column + 1

    Enum.find(~w(none started done), fn progress ->
      has_element?(live, "#board-#{team.id} li:nth-child(#{index})[data-progress=#{progress}]")
    end)
  end

  test "shows every team's board to anybody, coloured by progress", %{conn: conn} do
    event = event(%{name: "Wilderness Week"})
    team = team(event, %{webhook_url: "https://discord.example/secret"})
    other = team(event, %{team_name: "Others"})
    [untouched, started, done, waiting | _rest] = board(event).tiles

    Bingo.update_tile!(started, %{name: "Two fangs"})
    goal = item_goal(root(started), %{quantity: 2, item_id: item(%{image: "Fang.png"}).id})
    player = participant(event, %{team_id: team.id})
    player |> submission() |> Bingo.approve_submission!(%{requirement_id: goal.id})
    Bingo.force_complete_tile!(done.id, team.id)
    # Sent in, but nobody has looked at it.
    submission(player, %{})
    item_goal(root(waiting))

    {:ok, live, html} = live(conn, ~p"/boards/#{event.id}")

    assert html =~ "Wilderness Week"
    refute html =~ "secret"

    assert Enum.map([untouched, started, done, waiting], &progress(live, team, &1)) ==
             ~w(none started done none)

    assert progress(live, other, done) == "none"
    assert has_element?(live, "#board-#{team.id} li.border-orange-500 img[src$='/Fang.png']")
    assert has_element?(live, "#board-#{team.id} li[title='Two fangs: in progress']")
  end

  test "a gain is progress too, and shows up without reloading", %{conn: conn} do
    event = event()
    team = team(event)
    [tile | _rest] = board(event).tiles
    Bingo.add_metric_goal!(%{parent_id: root(tile).id, metric: "zulrah", target: 5})

    {:ok, live, _html} = live(conn, ~p"/boards/#{event.id}")
    assert progress(live, team, tile) == "none"

    for {gained, expected} <- [{1, "started"}, {5, "done"}] do
      Bingo.record_metric_gain!(%{
        event_id: event.id,
        team_id: team.id,
        metric: "zulrah",
        gained: gained
      })

      send(live.pid, :refresh)
      assert progress(live, team, tile) == expected
    end
  end

  test "keeps the tiles to itself until the event starts", %{conn: conn} do
    event = event(%{status: :open, starts_at: DateTime.add(DateTime.utc_now(), 1, :day)})
    [tile | _rest] = board(event).tiles
    Bingo.update_tile!(tile, %{name: "Surprise"})

    {:ok, live, html} = live(conn, ~p"/boards/#{event.id}")
    refute html =~ "Surprise"
    assert html =~ "revealed when the event starts"

    Bingo.update_event!(event, %{starts_at: DateTime.add(DateTime.utc_now(), -1, :minute)})
    send(live.pid, :refresh)
    assert has_element?(live, "#board li[title^='Surprise']")
  end

  test "stays up once the event is over", %{conn: conn} do
    event = event(%{status: :finished})
    team = team(event)
    board(event)
    {:ok, live, _html} = live(conn, ~p"/boards/#{event.id}")
    assert has_element?(live, "#board-#{team.id}")
  end

  test "says so when there is no board", %{conn: conn} do
    {:ok, _live, html} = live(conn, ~p"/boards/#{event().id}")
    assert html =~ "no board yet"
  end

  test "does not let on that a draft exists", %{conn: conn} do
    draft = event(%{status: :draft})
    # Never opened, and its dates have gone by.
    stale = event(%{status: :draft, ends_at: DateTime.add(DateTime.utc_now(), -1, :day)})
    board(stale)

    for id <- [draft.id, stale.id, Ash.UUID.generate(), "nope"] do
      assert {:error, {:redirect, %{to: "/", flash: flash}}} = live(conn, ~p"/boards/#{id}")
      assert flash["error"] =~ "no such board"
    end
  end

  test "is linked from the event, which is where the updates are turned on", %{conn: conn} do
    conn = sign_in(conn, bootstrap_admin())
    draft = event(%{status: :draft})
    running = event()

    {:ok, live, _html} = live(conn, ~p"/app/events/#{draft.id}")
    refute has_element?(live, "#public-board")

    {:ok, live, _html} = live(conn, ~p"/app/events/#{running.id}")
    assert has_element?(live, "#public-board[href='/boards/#{running.id}']")

    live |> element("button[phx-value-tab=settings]") |> render_click()
    live |> form("#event-settings", form: %{board_updates: true}) |> render_submit()
    assert Bingo.get_event!(running.id).board_updates
  end
end
