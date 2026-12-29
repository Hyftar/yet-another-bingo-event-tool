defmodule Yabet.Bingo.RosterTest do
  use Yabet.DataCase, async: true

  alias Yabet.Bingo
  alias Yabet.Bingo.BoardBosses
  alias Yabet.Bingo.Roster

  import Yabet.Fixtures

  defp goals(event, goals) do
    [tile | _rest] = board(event).tiles

    for goal <- goals do
      case goal do
        {:metric, metric} ->
          Bingo.add_metric_goal!(%{parent_id: root(tile).id, metric: metric, target: 10})

        {:item, tabs} ->
          item_goal(root(tile), %{
            item_id: item(%{collection_log: true, collection_log_tabs: tabs}).id
          })
      end
    end
  end

  test "groups players by team, leaves out who withdrew, and averages each team" do
    event = event()
    team = team(event)
    player_with_stats(event, %{total_level: 1000}, %{team_id: team.id})
    player_with_stats(event, %{total_level: 2000}, %{team_id: team.id})
    player_with_stats(event, %{total_level: 300}, %{team_id: team.id, status: :withdrawn})
    loose = player_with_stats(event, %{total_level: 600})

    roster = Roster.build(event)

    assert [%{players: [_, _], averages: %{total_level: 1500.0}}] = roster.teams
    assert [%{participant: %{id: id}}] = roster.unplaced
    assert id == loose.id
    assert roster.averages.total_level == 1200.0
  end

  test "takes levels from the best account and adds up the rest" do
    event = event(%{max_accounts_per_participant: 2})

    main = %{
      total_level: 2000,
      overall_experience: 200,
      combat_level: 126,
      kills: %{"zulrah" => 50}
    }

    alt = %{total_level: 500, overall_experience: 30, combat_level: 60, kills: %{"zulrah" => 7}}
    player = player_with_stats(event, main)
    {:ok, _} = Bingo.register_account(player.id, account_with_stats(alt).id)

    assert [%{stats: stats}] = Roster.build(event).unplaced
    assert %{total_level: 2000, overall_experience: 230, combat_level: 126} = stats
    assert stats.kills["zulrah"] == 57
  end

  test "an account without a snapshot is unknown, and unranked is no kills" do
    event = event()
    player_without_stats(event)
    player_with_stats(event, %{kills: %{"zulrah" => -1}})

    [unknown, unranked] = Roster.build(event).unplaced
    assert unknown.measures |> Map.values() |> Enum.uniq() == [nil]
    assert unranked.measures.boss_kills == 0
  end

  test "counts the bosses of the board's goals, or all of them when asked to" do
    event = event()

    goals(event,
      metric: "zulrah",
      metric: "mining",
      item: ["The Nightmare", "All Pets"],
      item: ["Slayer"]
    )

    player_with_stats(event, %{kills: %{"zulrah" => 10, "nightmare" => 5, "vorkath" => 100}})

    assert BoardBosses.list(event.id) == ["nightmare", "phosanis_nightmare", "zulrah"]
    assert [%{measures: %{boss_kills: 15}}] = Roster.build(event).unplaced

    event = Bingo.configure_balancing!(event, %{balance_board_bosses_only: false})
    assert [%{measures: %{boss_kills: 115}}] = Roster.build(event).unplaced
  end

  test "counts every boss when the board has none" do
    event = event()
    goals(event, metric: "mining")
    player_with_stats(event, %{kills: %{"vorkath" => 100}})

    assert [%{measures: %{boss_kills: 100}}] = Roster.build(event).unplaced
  end

  test "weighs every boss the same however many kills it takes" do
    event = event()
    player_with_stats(event, %{kills: %{"barrows_chests" => 2000, "tzkal_zuk" => 0}})
    player_with_stats(event, %{kills: %{"barrows_chests" => 0, "tzkal_zuk" => 2}})

    assert [100.0, 100.0] = Enum.map(Roster.build(event).unplaced, & &1.measures.boss_score)
  end
end
