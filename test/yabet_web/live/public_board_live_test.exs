defmodule YabetWeb.PublicBoardLiveTest do
  use YabetWeb.ConnCase, async: true

  alias Yabet.Bingo

  import Phoenix.LiveViewTest
  import Yabet.AccountsFixtures
  import Yabet.Fixtures

  defp show(live, team), do: live |> element("#team-tab-#{team.id}") |> render_click()

  defp square(tile), do: "#board li:nth-child(#{tile.row * 3 + tile.column + 1})"

  defp progress(live, team, tile) do
    show(live, team)

    Enum.find(~w(none started done), fn progress ->
      has_element?(live, "#{square(tile)}[data-progress=#{progress}]")
    end)
  end

  defp pick(live, tile), do: live |> element("#{square(tile)} button") |> render_click()

  # Makes the change and waits for the page to hear of it by itself.
  defp follow(live, message \\ :reload, change) do
    pid = live.pid
    :erlang.trace(pid, true, [:receive])
    change.()
    assert_receive {:trace, ^pid, :receive, ^message}, 3000
    :erlang.trace(pid, false, [:receive])
  end

  test "shows every team's board to anybody, on tabs, coloured by progress", %{conn: conn} do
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

    show(live, team)
    assert has_element?(live, "#board li.border-orange-500 img[src$='/Fang.png']")
    assert has_element?(live, "#board li[title='Two fangs: in progress']")
    assert has_element?(live, "#team-tab-#{team.id}", "1/9")
  end

  test "a gain is progress too, and shows up without reloading", %{conn: conn} do
    event = event()
    team = team(event)
    [tile | _rest] = board(event).tiles
    Bingo.add_metric_goal!(%{parent_id: root(tile).id, metric: "zulrah", target: 5})

    {:ok, live, _html} = live(conn, ~p"/boards/#{event.id}")
    assert progress(live, team, tile) == "none"

    for {gained, expected} <- [{1, "started"}, {5, "done"}] do
      follow(live, fn ->
        Bingo.record_metric_gain!(%{
          event_id: event.id,
          team_id: team.id,
          metric: "zulrah",
          gained: gained
        })
      end)

      assert progress(live, team, tile) == expected
    end
  end

  describe "the team" do
    setup do
      event = event()
      [behind, ahead] = for name <- ["Behind", "Ahead"], do: team(event, %{team_name: name})
      [tile, other | _rest] = board(event).tiles
      Bingo.force_complete_tile!(tile.id, ahead.id)

      %{event: event, behind: behind, ahead: ahead, tile: tile, other: other}
    end

    defp shown?(live, team), do: has_element?(live, "#team-tab-#{team.id}[aria-selected=true]")

    test "comes from the URL, which the tabs change", %{conn: conn, event: event} = context do
      {:ok, live, _html} = live(conn, ~p"/boards/#{event.id}?team=#{context.behind.id}")
      assert shown?(live, context.behind)
      refute shown?(live, context.ahead)

      show(live, context.ahead)
      assert_patch(live, ~p"/boards/#{event.id}?team=#{context.ahead.id}")
      assert shown?(live, context.ahead)
      assert has_element?(live, "#{square(context.tile)}[data-progress=done]")
    end

    test "is the one ahead without one, or with one that makes no sense", %{
      conn: conn,
      event: event,
      ahead: ahead
    } do
      stranger = team(event())

      for team <- [nil, "nope", "0", stranger.id] do
        {:ok, live, _html} = live(conn, ~p"/boards/#{event.id}?#{[team: team]}")
        assert shown?(live, ahead)
      end

      {:ok, live, _html} = live(conn, "/boards/#{event.id}?team[]=1")
      assert shown?(live, ahead)
    end

    test "stays when it is overtaken, but not when it is gone", %{conn: conn} = context do
      %{event: event, ahead: ahead, behind: behind, tile: tile, other: other} = context
      {:ok, live, _html} = live(conn, ~p"/boards/#{event.id}")

      follow(live, fn ->
        for tile <- [tile, other], do: Bingo.force_complete_tile!(tile.id, behind.id)
      end)

      assert has_element?(live, "#team-tabs a:first-child", "Behind")
      assert shown?(live, ahead)

      late = team(event, %{team_name: "Late"})
      {:ok, live, _html} = live(conn, ~p"/boards/#{event.id}?team=#{late.id}")
      assert shown?(live, late)
      follow(live, fn -> Bingo.remove_team!(late) end)
      assert shown?(live, behind)
    end
  end

  describe "picking a tile" do
    setup %{conn: conn} do
      event = event()
      [team, other] = for name <- ["Ahead", "Behind"], do: team(event, %{team_name: name})
      [tile, empty | _rest] = board(event).tiles
      tile = Bingo.update_tile!(tile, %{name: "Two fangs", description: "Any will do", points: 3})
      root = root(Bingo.get_tile!(tile.id, load: [:requirements]))

      goal = item_goal(root, %{quantity: 2, item_id: item(%{name: "Osmumten's fang"}).id})
      group = Bingo.add_group!(%{parent_id: root.id, operator: :count, required_count: 1})

      metric =
        Bingo.add_metric_goal!(%{parent_id: group.id, metric: "zulrah", target: 1_000_000})

      event
      |> participant(%{team_id: team.id})
      |> submission()
      |> Bingo.approve_submission!(%{requirement_id: goal.id})

      {:ok, live, _html} = live(conn, ~p"/boards/#{event.id}")

      %{
        live: live,
        event: event,
        team: team,
        other: other,
        tile: tile,
        empty: empty,
        goal: goal,
        metric: metric
      }
    end

    test "shows what it asks for, and how the team on screen is doing", context do
      %{live: live, team: team, other: other} = context
      show(live, other)
      refute has_element?(live, "#tile-panel")

      pick(live, context.tile)
      assert has_element?(live, "#tile-panel-title", "Two fangs")
      assert has_element?(live, "#tile-panel", "Any will do")
      assert has_element?(live, "#tile-panel", "3 pts")
      assert has_element?(live, "#team-progress h3", "Behind")
      assert has_element?(live, "#goal-#{context.goal.id}", "0 / 2")
      assert has_element?(live, "#goal-#{context.metric.id}", "0 / 1,000,000")
      assert has_element?(live, "#tile-status", "No progress")

      # Stays open from one team to the next.
      show(live, team)
      assert has_element?(live, "#team-progress h3", "Ahead")
      assert has_element?(live, "#goal-#{context.goal.id}", "Osmumten's fang")
      assert has_element?(live, "#goal-#{context.goal.id}", "1 / 2")
      assert has_element?(live, "#tile-status", "In progress")
    end

    test "changes tiles while open, and closes", %{live: live} = context do
      pick(live, context.tile)
      pick(live, context.empty)
      assert has_element?(live, "#tile-panel", "no goals yet")

      live |> element("#close-tile") |> render_click()
      refute has_element?(live, "#tile-panel")
    end

    test "keeps up with the event", %{live: live, event: event, other: other} = context do
      show(live, other)
      pick(live, context.tile)
      follow(live, fn -> Bingo.force_complete_tile!(context.tile.id, other.id) end)
      assert has_element?(live, "#tile-status", "completed by an admin")

      follow(live, fn ->
        starts_at = DateTime.add(DateTime.utc_now(), 1, :day)
        Bingo.update_event!(event, %{status: :open, starts_at: starts_at})
      end)

      refute has_element?(live, "#tile-panel")
    end

    test "ignores a tile that is not on the board", %{live: live} do
      render_hook(live, "open-tile", %{"tile" => "nope"})
      refute has_element?(live, "#tile-panel")
    end
  end

  test "a tile can be picked before there are any teams", %{conn: conn} do
    event = event()
    [tile | _rest] = board(event).tiles
    item_goal(root(tile), %{quantity: 4, item_id: item(%{name: "Whip"}).id})
    {:ok, live, _html} = live(conn, ~p"/boards/#{event.id}")

    live |> element("#board li:first-child button") |> render_click()
    assert has_element?(live, "#tile-panel", "Whip")
    refute has_element?(live, "#team-tabs")
  end

  test "keeps the tiles to itself until the event starts", %{conn: conn} do
    event = event(%{status: :open, starts_at: DateTime.add(DateTime.utc_now(), 1, :day)})
    [tile | _rest] = board(event).tiles
    Bingo.update_tile!(tile, %{name: "Surprise"})

    {:ok, live, html} = live(conn, ~p"/boards/#{event.id}")
    refute html =~ "Surprise"
    assert html =~ "revealed when the event starts"

    follow(live, fn ->
      Bingo.update_event!(event, %{starts_at: DateTime.add(DateTime.utc_now(), -1, :minute)})
    end)

    assert has_element?(live, "#board li[title^='Surprise']")
  end

  test "reveals them when the time comes, with nothing written to say so", %{conn: conn} do
    event =
      event(%{status: :open, starts_at: DateTime.add(DateTime.utc_now(), 500, :millisecond)})

    board(event)
    {:ok, live, _html} = live(conn, ~p"/boards/#{event.id}")
    refute has_element?(live, "#board")

    follow(live, :catch_up, fn -> :ok end)
    assert has_element?(live, "#board")
  end

  test "catches up now and then with what nobody announced", %{conn: conn} do
    event = event()
    [tile | _rest] = board(event).tiles
    item = item(%{image: "Old.png"})
    Bingo.set_tile_image!(tile, item.id)
    {:ok, live, _html} = live(conn, ~p"/boards/#{event.id}")

    item(%{game_id: item.game_id, name: item.name, image: "New.png"})
    send(live.pid, :catch_up)
    assert has_element?(live, "#board img[src$='/New.png']")
  end

  test "stays up once the event is over", %{conn: conn} do
    event = event(%{status: :finished})
    team = team(event)
    board(event)
    {:ok, live, _html} = live(conn, ~p"/boards/#{event.id}")
    assert has_element?(live, "#team-tab-#{team.id}")
    assert has_element?(live, "#board li")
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
