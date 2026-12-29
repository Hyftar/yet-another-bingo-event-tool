defmodule Yabet.Bingo.TeamTest do
  use Yabet.DataCase, async: true

  alias Yabet.Bingo
  alias Yabet.Bingo.RemovedTeam

  import Yabet.Fixtures

  test "a player cannot join a team of another event" do
    player = participant(event())
    other = team(event())

    assert {:error, error} = Bingo.assign_team(player, other.id)
    assert Exception.message(error) =~ "is not playing in this event"
  end

  test "a deleted team comes back with its id and its players" do
    event = event()
    team = team(event, %{webhook_url: "https://example.com/hook"})
    [stays, leaves] = for _ <- 1..2, do: participant(event, %{team_id: team.id})

    assert {:ok, removed} = RemovedTeam.remove(team)
    assert Ash.reload!(stays).team_id == nil

    other = team(event)
    leaves |> Ash.reload!() |> Bingo.assign_team!(other.id)

    assert :ok = RemovedTeam.restore(removed)

    assert %{team_name: "Grape Nutz", webhook_url: "https://example.com/hook"} =
             Bingo.get_team!(team.id)

    assert Ash.reload!(stays).team_id == team.id
    assert Ash.reload!(leaves).team_id == other.id
  end

  test "a team with something to lose is not deleted" do
    event = event()
    [tile | _rest] = board(event).tiles

    submitted = team(event)
    submission(participant(event, %{team_id: submitted.id}))
    forced = team(event)
    Bingo.force_complete_tile!(tile.id, forced.id)
    gained = team(event)

    Bingo.record_metric_gain!(%{
      event_id: event.id,
      team_id: gained.id,
      metric: "zulrah",
      gained: 1
    })

    summarised = team(event)
    Repo.insert!(%Yabet.Schemas.Player{username: "zezima", team_id: summarised.id})
    idle = team(event)

    Bingo.record_metric_gain!(%{
      event_id: event.id,
      team_id: idle.id,
      metric: "zulrah",
      gained: 0
    })

    for team <- [submitted, forced, gained, summarised] do
      assert {:error, _reason} = RemovedTeam.remove(team)
      assert {:ok, _team} = Bingo.get_team(team.id)
    end

    assert {:ok, _removed} = RemovedTeam.remove(idle)
  end
end
