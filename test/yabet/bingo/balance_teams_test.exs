defmodule Yabet.Bingo.BalanceTeamsTest do
  use Yabet.DataCase, async: true

  alias Yabet.Bingo
  alias Yabet.Bingo.BalanceTeams
  alias Yabet.Bingo.Roster

  import Yabet.Fixtures

  defp weights(event, levels, combat, bosses) do
    Bingo.configure_balancing!(event, %{
      balance_level_weight: levels,
      balance_combat_weight: combat,
      balance_boss_weight: bosses
    })
  end

  defp averages(event, measure) do
    Enum.map(Roster.build(event).teams, & &1.averages[measure])
  end

  defp team_ids(event) do
    event.id |> Bingo.list_participants_for_event!() |> Map.new(&{&1.id, &1.team_id})
  end

  # Good at one thing each, so that no split balances both at once.
  defp specialists(event) do
    for {combat, kills} <- [{126, 0}, {126, 1000}, {60, 0}, {60, 1000}, {126, 1000}, {60, 0}] do
      player_with_stats(event, %{combat_level: combat, kills: %{"zulrah" => kills}})
    end
  end

  test "creates the teams that are missing and spreads the players over them" do
    event = event()
    team(event, %{team_name: "Team 2"})

    for level <- [2200, 2100, 900, 800, 1500, 1500],
        do: player_with_stats(event, %{total_level: level})

    assert {:ok, %{created: [_, _]}} = BalanceTeams.run(event, team_count: 3)

    roster = Roster.build(event)
    assert Enum.map(roster.teams, & &1.team.team_name) == ["Team 1", "Team 2", "Team 3"]
    assert Enum.map(roster.teams, &length(&1.players)) == [2, 2, 2]
    assert averages(event, :total_level) == [1500.0, 1500.0, 1500.0]
  end

  test "goes by the weights" do
    event = event()
    for name <- ["A", "B"], do: team(event, %{team_name: name})
    # Combat pairs up only as 126+60+60 against 126+126+60 or the like, so take four
    # players where the two measures want opposite pairings.
    for {combat, level} <- [{120, 2000}, {100, 1000}, {80, 2000}, {60, 1000}] do
      player_with_stats(event, %{combat_level: combat, total_level: level, overall_experience: 1})
    end

    {:ok, _} = event |> weights(0, 10, 0) |> BalanceTeams.run()
    assert averages(event, :combat_level) == [90.0, 90.0]

    {:ok, _} = event |> weights(10, 0, 0) |> BalanceTeams.run()
    assert averages(event, :total_level) == [1500.0, 1500.0]
  end

  test "goes by activity when asked to, and takes the unknown for average" do
    event = event()
    for name <- ["A", "B"], do: team(event, %{team_name: name})

    # Alike in everything else.
    players =
      for days <- [30, 20, 10, 0, nil, nil] do
        player = player_with_stats(event)
        [account] = Ash.load!(player, :accounts).accounts
        if days, do: activity(account, days)
        player
      end

    Bingo.configure_balancing!(event, %{
      balance_level_weight: 0,
      balance_combat_weight: 0,
      balance_boss_weight: 0
    })

    assert {:error, :no_weights} = BalanceTeams.run(event)

    event = Bingo.configure_balancing!(event, %{balance_activity_weight: 3})
    {:ok, _} = BalanceTeams.run(event)
    assert averages(event, :active_days) == [15.0, 15.0]

    teams = team_ids(event)
    assert Enum.count(players, &teams[&1.id]) == 6
  end

  test "boss kills only matter on the bosses that count" do
    event = event()
    for name <- ["A", "B"], do: team(event, %{team_name: name})
    [tile | _rest] = board(event).tiles
    Bingo.add_metric_goal!(%{parent_id: root(tile).id, metric: "zulrah", target: 10})

    for kills <- [100, 90, 10, 0],
        do: player_with_stats(event, %{kills: %{"zulrah" => kills, "vorkath" => 5}})

    {:ok, _} = event |> weights(0, 0, 5) |> BalanceTeams.run()
    assert averages(event, :boss_kills) == [50.0, 50.0]
  end

  test "leaves players where they are when only placing the others" do
    event = event()
    [one, two] = for name <- ["A", "B"], do: team(event, %{team_name: name})
    kept = player_with_stats(event, %{total_level: 2277}, %{team_id: one.id})
    weak = player_with_stats(event, %{total_level: 500})
    strong = player_with_stats(event, %{total_level: 2000})
    good = player_with_stats(event, %{total_level: 1900})

    assert {:ok, %{moves: moves}} = BalanceTeams.run(event, players: :unplaced)

    refute Map.has_key?(moves, kept.id)
    teams = team_ids(event)
    assert teams[kept.id] == one.id
    assert teams[weak.id] == one.id
    assert teams[strong.id] == two.id
    assert teams[good.id] == two.id
  end

  test "counts a player without stats as average" do
    event = event()
    for name <- ["A", "B"], do: team(event, %{team_name: name})
    unknown = player_without_stats(event)
    for level <- [2000, 1000, 1500], do: player_with_stats(event, %{total_level: level})

    assert {:ok, _} = BalanceTeams.run(event)
    assert team_ids(event)[unknown.id]
    assert averages(event, :total_level) == [1500.0, 1500.0]
  end

  test "undoing puts everybody back and removes the teams it created" do
    event = event()
    one = team(event)
    placed = player_with_stats(event, %{}, %{team_id: one.id})
    specialists(event)
    before = team_ids(event)

    {:ok, balanced} = BalanceTeams.run(event, team_count: 4)
    assert length(Bingo.list_teams_for_event!(event.id)) == 4

    assert :ok = BalanceTeams.undo(balanced)
    assert team_ids(event) == before
    assert before[placed.id] == one.id
    assert [%{id: id}] = Bingo.list_teams_for_event!(event.id)
    assert id == one.id
  end

  test "undoing leaves alone what has changed since" do
    event = event()
    [one, two] = for name <- ["A", "B"], do: team(event, %{team_name: name})
    [player | _rest] = specialists(event)

    {:ok, balanced} = BalanceTeams.run(event, team_count: 3)
    [created] = balanced.created
    {nil, to} = balanced.moves[player.id]
    elsewhere = Enum.find([one.id, two.id, created], &(&1 != to))
    player |> Ash.reload!() |> Bingo.assign_team!(elsewhere)

    # Something the created team would lose.
    submission(Ash.reload!(player), %{team_id: created})

    assert :ok = BalanceTeams.undo(balanced)
    assert team_ids(event)[player.id] == elsewhere
    assert {:ok, _team} = Bingo.get_team(created)
  end

  test "pressing it again changes nothing, even between players who are alike" do
    event = event()
    for _ <- 1..5, do: player_without_stats(event)
    for level <- 1..15, do: player_with_stats(event, %{total_level: 500 + level * level * 7})

    {:ok, _} = BalanceTeams.run(event, team_count: 3)
    assert {:ok, %{moves: moves}} = BalanceTeams.run(event)
    assert moves == %{}
  end

  test "gives no place to somebody without an account" do
    event = event()
    specialists(event)
    ghost = participant(event)

    {:ok, _} = BalanceTeams.run(event, team_count: 2)
    assert team_ids(event)[ghost.id] == nil
  end

  describe "refuses" do
    test "an event that is over" do
      event = event(%{status: :finished})
      specialists(event)
      assert BalanceTeams.run(event, team_count: 2) == {:error, :finished}
    end

    test "when nothing has a weight" do
      event = weights(event(), 0, 0, 0)
      specialists(event)
      assert BalanceTeams.run(event, team_count: 2) == {:error, :no_weights}
    end

    test "when there is nobody to place" do
      event = event()
      assert BalanceTeams.run(event, team_count: 2) == {:error, :nobody_to_place}

      player_with_stats(event, %{}, %{team_id: team(event).id})

      assert BalanceTeams.run(event, players: :unplaced, team_count: 2) ==
               {:error, :nobody_to_place}
    end

    test "too few teams, or more than there are players, and creates none" do
      event = event()
      specialists(event)
      assert BalanceTeams.run(event) == {:error, :too_few_teams}
      assert BalanceTeams.run(event, team_count: 7) == {:error, :more_teams_than_players}
      assert Bingo.list_teams_for_event!(event.id) == []
    end
  end
end
