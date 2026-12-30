defmodule YabetWeb.EventTeamsLiveTest do
  use YabetWeb.ConnCase, async: true
  use Oban.Testing, repo: Yabet.Repo

  alias Yabet.Bingo
  alias Yabet.Workers.RefreshAccountWorker

  import Phoenix.LiveViewTest
  import Yabet.AccountsFixtures
  import Yabet.Fixtures

  setup %{conn: conn} do
    %{
      conn: sign_in(conn, bootstrap_admin()),
      event: event(%{status: :open, starts_at: tomorrow()})
    }
  end

  defp tomorrow, do: DateTime.add(DateTime.utc_now(), 1, :day)

  defp open_teams(conn, event) do
    {:ok, live, _html} = live(conn, ~p"/app/events/#{event.id}")
    live |> element("button[phx-value-tab=teams]") |> render_click()
    live
  end

  defp team_names(event), do: Enum.map(Bingo.list_teams_for_event!(event.id), & &1.team_name)
  defp team_of(participant), do: Ash.reload!(participant).team_id

  defp balance(live, params \\ %{}) do
    live |> form("#balance-form", balance: params) |> render_submit()
  end

  test "teams are added, renamed, deleted and brought back", %{conn: conn, event: event} do
    live = open_teams(conn, event)

    live |> form("#add-team", team_name: "Grapes") |> render_submit()
    assert [team] = Bingo.list_teams_for_event!(event.id)
    player = player_with_stats(event, %{}, %{team_id: team.id})

    live |> element("#edit-team-#{team.id}") |> render_click()
    live |> form("#rename-#{team.id}", team_name: "Olives") |> render_submit()
    assert has_element?(live, "#team-#{team.id} h3", "Olives")

    live |> element("#remove-team-#{team.id}") |> render_click()
    refute has_element?(live, "#team-#{team.id}")
    assert team_names(event) == []
    assert has_element?(live, "#teams-undo", "Deleted Olives")

    live |> element("#undo-teams") |> render_click()
    assert has_element?(live, "#team-#{team.id} #player-#{player.id}")
    refute has_element?(live, "#teams-undo")
  end

  test "a team without a name is refused, new or renamed", %{conn: conn, event: event} do
    team = team(event)
    live = open_teams(conn, event)

    assert live |> form("#add-team", team_name: "  ") |> render_submit() =~ "needs a name"
    live |> element("#edit-team-#{team.id}") |> render_click()
    assert live |> form("#rename-#{team.id}", team_name: " ") |> render_submit() =~ "needs a name"
    assert team_names(event) == [team.team_name]
  end

  test "a team with submissions cannot be deleted", %{conn: conn, event: event} do
    team = team(event)
    submission(participant(event, %{team_id: team.id}))
    live = open_teams(conn, event)

    assert live |> element("#remove-team-#{team.id}") |> render_click() =~ "cannot be deleted"
    assert has_element?(live, "#team-#{team.id}")
  end

  test "a player is moved onto a team and off it", %{conn: conn, event: event} do
    team = team(event)
    player = player_with_stats(event)
    live = open_teams(conn, event)
    assert has_element?(live, "#unplaced #player-#{player.id}")

    live |> form("#move-#{player.id}", team_id: team.id) |> render_change()
    assert has_element?(live, "#team-#{team.id} #player-#{player.id}")
    assert team_of(player) == team.id

    live |> form("#move-#{player.id}", team_id: "") |> render_change()
    assert team_of(player) == nil
  end

  test "a team of another event is not one to move a player to", %{conn: conn, event: event} do
    player = player_with_stats(event)
    other = team(event())
    live = open_teams(conn, event)

    render_change(live, "move-player", %{participant_id: player.id, team_id: "#{other.id}"})
    assert team_of(player) == nil
  end

  test "balancing creates the teams, places everybody, and can be undone", context do
    %{conn: conn, event: event} = context

    players =
      for level <- [2000, 1900, 600, 500], do: player_with_stats(event, %{total_level: level})

    live = open_teams(conn, event)

    balance(live, %{team_count: 2, balance_combat_weight: 0})

    assert team_names(event) == ["Team 1", "Team 2"]
    assert Bingo.get_event!(event.id).balance_combat_weight == 0
    refute has_element?(live, "#unplaced")

    for team <- Bingo.list_teams_for_event!(event.id) do
      assert has_element?(live, "#compare-#{team.id}", "average")
    end

    assert has_element?(live, "#teams-undo", "4 players")
    live |> element("#undo-teams") |> render_click()
    assert team_names(event) == []
    assert Enum.map(players, &team_of/1) == [nil, nil, nil, nil]
  end

  test "the weights are saved as they are changed", %{conn: conn, event: event} do
    player_with_stats(event)
    live = open_teams(conn, event)

    live |> form("#balance-form", balance: %{balance_boss_weight: 9}) |> render_change()
    assert has_element?(live, "#balance_boss_weight-value", "9")
    assert Bingo.get_event!(event.id).balance_boss_weight == 9

    none = %{balance_level_weight: 0, balance_combat_weight: 0, balance_boss_weight: 0}
    live |> form("#balance-form", balance: none) |> render_change()
    assert has_element?(live, "#balance-teams[disabled]")

    # Not something the sliders can send.
    render_change(live, "configure-balancing", %{balance: %{balance_boss_weight: "11"}})
    assert Bingo.get_event!(event.id).balance_boss_weight == 0
  end

  test "shows how active players are, and who that is unknown of", %{conn: conn, event: event} do
    [known, unknown] = for _ <- 1..2, do: player_with_stats(event)
    [account] = Ash.load!(known, :accounts).accounts
    activity(account, 17)

    live = open_teams(conn, event)
    assert has_element?(live, "#player-#{known.id} td", "17 of 30")
    assert has_element?(live, "#player-#{unknown.id} td", "Unknown")
    refute has_element?(live, "#activity-unknown")

    # Off, so nobody has been keeping it up to date.
    live |> form("#balance-form", balance: %{balance_boss_weight: 4}) |> render_change()
    refute_enqueued(worker: RefreshAccountWorker)

    live |> form("#balance-form", balance: %{balance_activity_weight: 4}) |> render_change()
    assert length(all_enqueued(worker: RefreshAccountWorker)) == 2
    assert Bingo.get_event!(event.id).balance_activity_weight == 4
    assert has_element?(live, "#activity-unknown", "1 player ")
  end

  test "says which bosses count, and follows the switch", %{conn: conn, event: event} do
    [tile | _rest] = board(event).tiles
    Bingo.add_metric_goal!(%{parent_id: root(tile).id, metric: "zulrah", target: 10})
    player = player_with_stats(event, %{kills: %{"zulrah" => 12, "vorkath" => 300}})

    live = open_teams(conn, event)
    assert has_element?(live, "#counted-bosses", "Zulrah")
    assert has_element?(live, "#player-#{player.id} td", "12")

    live |> form("#balance-form", balance: %{balance_board_bosses_only: false}) |> render_change()
    assert has_element?(live, "#counted-bosses", "Every boss counts")
    assert has_element?(live, "#player-#{player.id} td", "312")
  end

  test "an event being played only places latecomers unless told otherwise", %{conn: conn} do
    running = event()
    [one, two] = for name <- ["A", "B"], do: team(running, %{team_name: name})
    placed = player_with_stats(running, %{}, %{team_id: one.id})
    late = player_with_stats(running)

    live = open_teams(conn, running)
    refute has_element?(live, "#balance-teams[data-confirm]")
    balance(live)

    assert team_of(placed) == one.id
    assert team_of(late) == two.id

    live |> form("#balance-form", balance: %{players: "everyone"}) |> render_change()
    assert has_element?(live, "#balance-teams[data-confirm]")
  end

  test "a finished event has nothing left to balance", %{conn: conn} do
    finished = event(%{status: :finished})
    team = team(finished)
    player_with_stats(finished, %{}, %{team_id: team.id})

    live = open_teams(conn, finished)
    refute has_element?(live, "#balance-form")
    assert has_element?(live, "#team-#{team.id}")
  end

  test "says who has no stats, and asks Wise Old Man for them", %{conn: conn, event: event} do
    player_without_stats(event)
    live = open_teams(conn, event)
    assert has_element?(live, "#without-stats", "1 player")

    assert live |> element("#refresh-stats") |> render_click() =~ "Asking Wise Old Man"
    assert_enqueued(worker: RefreshAccountWorker)
  end

  test "somebody registering shows up on their own", %{conn: conn, event: event} do
    live = open_teams(conn, event)
    player = player_with_stats(event)

    # The page waits for things to settle; this is that wait being over.
    send(live.pid, :reload_roster)
    assert has_element?(live, "#unplaced #player-#{player.id}")
  end

  test "an event that started in the meantime is not reshuffled without asking", context do
    %{conn: conn, event: event} = context
    team = team(event)

    placed =
      for level <- [2000, 600],
          do: player_with_stats(event, %{total_level: level}, %{team_id: team.id})

    live = open_teams(conn, event)
    Bingo.update_event!(event, %{starts_at: DateTime.add(DateTime.utc_now(), -1, :hour)})

    assert balance(live, %{team_count: 2}) =~ "has started"
    assert Enum.map(placed, &team_of/1) == [team.id, team.id]
    assert has_element?(live, "#balance-teams[data-confirm]")
  end

  test "changing one weight leaves what another admin saved alone", %{conn: conn, event: event} do
    player_with_stats(event)
    live = open_teams(conn, event)
    Bingo.configure_balancing!(event, %{balance_boss_weight: 9})

    render_change(live, "configure-balancing", %{
      _target: ["balance", "balance_combat_weight"],
      balance: %{balance_level_weight: "5", balance_combat_weight: "2", balance_boss_weight: "5"}
    })

    assert %{balance_combat_weight: 2, balance_boss_weight: 9} = Bingo.get_event!(event.id)
  end

  test "the number of teams follows the teams until it is typed", %{conn: conn, event: event} do
    [first | _rest] = for name <- ~w(A B C), do: team(event, %{team_name: name})
    for _ <- 1..4, do: player_with_stats(event)
    live = open_teams(conn, event)

    live
    |> form("#balance-form", balance: %{balance_boss_weight: 9})
    |> render_change(%{_target: ["balance", "balance_boss_weight"]})

    live |> element("#remove-team-#{first.id}") |> render_click()
    assert has_element?(live, "#balance_team_count[value='2']")

    assert balance(live, %{team_count: ""}) =~ "how many teams"
    assert team_names(event) == ["B", "C"]
  end
end
