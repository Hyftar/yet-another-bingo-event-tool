defmodule Yabet.Bingo.TeamTest do
  use Yabet.DataCase, async: true

  alias Yabet.Bingo
  alias Yabet.Bingo.ConfiguredTeam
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

  test "a deleted team comes back with its channel and settings" do
    settings = %{
      discord_channel_id: "710000000000000000",
      board_updates: false,
      board_updates_cron: "0 9 * * *",
      board_updates_timezone: "America/Toronto"
    }

    team = event() |> team() |> Bingo.connect_team_channel!("710000000000000000")
    team = team |> Bingo.note_team_welcome!("1") |> Bingo.configure_team!(settings)

    {:ok, removed} = RemovedTeam.remove(team)
    assert :ok = RemovedTeam.restore(removed)

    ignored = [:__meta__, :__metadata__, :updated_at, :event, :participants]
    restored = Bingo.get_team!(team.id)
    assert Map.drop(restored, ignored) == Map.drop(Ash.load!(team, []), ignored)
  end

  test "settings that could not work are refused" do
    team = team(event())

    for {settings, message} <- [
          {%{discord_channel_id: "#general"}, "must be a Discord ID"},
          {%{board_updates_cron: "daily"}, "must be a cron expression"},
          {%{board_updates_cron: "0 9 * * *"}, "is required"}
        ] do
      assert {:error, error} = Bingo.configure_team(team, settings)
      assert Exception.message(error) =~ message
    end
  end

  test "changed settings are put back, but not over a later change" do
    team = team(event())
    one = "710000000000000001"
    after_one = Bingo.configure_team!(team, %{discord_channel_id: one, board_updates: false})
    change = ConfiguredTeam.new(team, after_one)
    Bingo.configure_team!(after_one, %{discord_channel_id: "710000000000000002"})

    assert :ok = ConfiguredTeam.undo(change)

    assert %{discord_channel_id: "710000000000000002", board_updates: true} =
             Bingo.get_team!(team.id)

    assert ConfiguredTeam.new(team, team) == nil
    {:ok, _removed} = RemovedTeam.remove(team)
    assert :ok = ConfiguredTeam.undo(change)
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
