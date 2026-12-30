defmodule Yabet.Bingo.TeamChannelTest do
  use Yabet.DataCase, async: true
  use Oban.Testing, repo: Yabet.Repo

  alias Yabet.Bingo
  alias Yabet.Bingo.BalanceTeams
  alias Yabet.Bingo.RemovedTeam
  alias Yabet.Bingo.RosterNotifier
  alias Yabet.Bingo.TeamChannel
  alias Yabet.Discord.Api.Stub
  alias Yabet.Workers.CreateTeamChannelWorker
  alias Yabet.Workers.PostTeamWelcomeWorker
  alias Yabet.Workers.SyncChannelAccessWorker

  import Yabet.DiscordFixtures
  import Yabet.Fixtures

  @channel 710_000_000_000_000_000
  @channel_id to_string(@channel)
  @view_channel 1024

  setup do
    Stub.setup()
    %{event: event(%{name: "Summer", discord_guild_id: guild_id()})}
  end

  defp user_id, do: "8#{String.pad_leading("#{System.unique_integer([:positive])}", 17, "0")}"

  defp player(event, team, attrs \\ %{}) do
    participant(
      event,
      Map.merge(%{team_id: team && team.id, discord_user_id: user_id()}, attrs)
    )
  end

  defp create(team), do: perform_job(CreateTeamChannelWorker, %{team_id: team.id})

  defp connected(team), do: Bingo.connect_team_channel!(team, @channel_id)

  # Runs what is queued about members, and says who was let in and out of which channel.
  defp run_syncs do
    for job <- all_enqueued(worker: SyncChannelAccessWorker) do
      perform_job(SyncChannelAccessWorker, job.args)
      Repo.delete!(job)
    end

    collect([])
  end

  defp collect(calls) do
    receive do
      {:discord, :put_channel_permission, [_channel, id, _permission]} ->
        collect([{:in, to_string(id)} | calls])

      {:discord, :delete_channel_permission, [_channel, id]} ->
        collect([{:out, to_string(id)} | calls])
    after
      0 -> Enum.sort(calls)
    end
  end

  defp api_error(status), do: {:error, %{status_code: status, response: %{message: "no"}}}

  describe "creating one" do
    test "makes a private channel, fills in its ID, and lets the players in", %{event: event} do
      team = team(event, %{team_name: "Grapes"})
      other = team(event)
      [one, two] = for _ <- 1..2, do: player(event, team)
      player(event, team, %{status: :withdrawn})
      player(event, team, %{discord_user_id: nil})
      player(event, other)

      assert :ok = create(team)

      assert_received {:discord, :create_channel, [guild, channel]}
      assert guild == String.to_integer(guild_id())
      assert %{name: "Grapes", type: 0} = channel

      # The role everybody has is kept out, and the bot is not.
      assert [%{id: ^guild, type: 0, deny: "1024"}, %{type: 1, allow: allow}] =
               channel.permission_overwrites

      assert Bitwise.band(String.to_integer(allow), @view_channel) != 0

      assert %{discord_channel_id: @channel_id, discord_created_channel_id: @channel_id} =
               Bingo.get_team!(team.id)

      assert run_syncs() ==
               Enum.sort([{:in, one.discord_user_id}, {:in, two.discord_user_id}])
    end

    test "is not done twice, or without a server to do it in", %{event: event} do
      team = team(event)
      assert TeamChannel.enqueue([team]) == 1
      assert TeamChannel.enqueue([team, connected(team(event))]) == 1
      assert [_only] = all_enqueued(worker: CreateTeamChannelWorker)

      assert {:cancel, :has_channel} = create(connected(team))
      assert {:cancel, :missing_server} = create(team(event()))
      assert {:cancel, :team_not_found} = perform_job(CreateTeamChannelWorker, %{team_id: 0})
      refute_received {:discord, :create_channel, _}
    end

    test "does not leave a channel behind when the team got one meanwhile", %{event: event} do
      team = Ash.load!(team(event), :event)
      Bingo.configure_team!(team, %{discord_channel_id: channel_id()})

      assert {:error, {:not_saved, _stale}} = TeamChannel.create(team)
      assert_received {:discord, :delete_channel, [@channel]}
      assert Bingo.get_team!(team.id).discord_channel_id == channel_id()
      assert all_enqueued(worker: PostTeamWelcomeWorker) == []
    end

    test "says so when Discord refuses, and retries what may pass", %{event: event} do
      RosterNotifier.subscribe(event.id)
      team = team(event, %{team_name: "Grapes"})

      Stub.answer(:create_channel, api_error(403))
      assert {:cancel, _reason} = create(team)
      assert_received {:team_channel_failed, "Grapes", :forbidden}

      Stub.answer(:create_channel, api_error(503))
      assert {:error, _reason} = create(team)
      refute_received {:team_channel_failed, _, _}

      assert {:error, _reason} =
               perform_job(CreateTeamChannelWorker, %{team_id: team.id}, attempt: 5)

      assert_received {:team_channel_failed, "Grapes", :unavailable}
      assert Bingo.get_team!(team.id).discord_channel_id == nil
    end
  end

  describe "the first message" do
    test "explains how to play, once", %{event: event} do
      team = event |> team(%{team_name: "Grapes"}) |> connected()

      assert :ok = perform_job(PostTeamWelcomeWorker, %{team_id: team.id})
      assert_received {:discord, :create_message, [@channel, message]}
      assert message.content =~ "**Grapes** for **Summer**"

      [%{fields: [drops, metrics, board]}] = message.embeds
      assert drops.value =~ "/submit"
      assert metrics.value =~ "tracked automatically"
      assert board.value =~ "/boards/#{event.id}?team=#{team.id}"

      assert {:cancel, _reason} = perform_job(PostTeamWelcomeWorker, %{team_id: team.id})
      refute_received {:discord, :create_message, _}
    end

    test "is not for a channel that was typed in", %{event: event} do
      team = team(event, %{discord_channel_id: channel_id()})
      assert {:cancel, _reason} = perform_job(PostTeamWelcomeWorker, %{team_id: team.id})
      refute_received {:discord, :create_message, _}
    end
  end

  describe "the members" do
    test "follow the team they are on", %{event: event} do
      from = connected(team(event))
      to = connected(team(event))
      player = player(event, nil)
      id = player.discord_user_id
      assert run_syncs() == []

      player = Bingo.assign_team!(player, from.id)
      assert run_syncs() == [{:in, id}]

      player = Bingo.assign_team!(player, to.id)
      assert run_syncs() == [{:in, id}, {:out, id}]

      player = Bingo.withdraw_participant!(player)
      assert run_syncs() == [{:out, id}]

      player |> Ash.Changeset.for_update(:update, %{status: :active}) |> Ash.update!()
      assert run_syncs() == [{:in, id}]
    end

    test "are only touched in a channel created here", %{event: event} do
      typed = team(event, %{discord_channel_id: channel_id()})
      Bingo.assign_team!(player(event, nil), typed.id)
      assert all_enqueued(worker: SyncChannelAccessWorker) == []
    end

    test "are still kept up to date while the team uses another channel", %{event: event} do
      team = connected(team(event))
      player = player(event, team)
      Bingo.configure_team!(team, %{discord_channel_id: channel_id()})
      run_syncs()

      Bingo.assign_team!(player, nil)
      [job] = all_enqueued(worker: SyncChannelAccessWorker)
      assert :ok = perform_job(SyncChannelAccessWorker, job.args)
      assert_received {:discord, :delete_channel_permission, [@channel, _id]}
    end

    test "who have no access to lose are fine as they are", %{event: event} do
      RosterNotifier.subscribe(event.id)
      team = connected(team(event))
      args = %{team_id: team.id, event_id: event.id, discord_user_id: user_id()}

      Stub.answer(:delete_channel_permission, api_error(404))
      assert :ok = perform_job(SyncChannelAccessWorker, args)
      refute_received {:team_channel_failed, _, _}
    end
  end

  describe "nobody is left in the channel of a team they are not on" do
    test "when a deleted team comes back after they joined another", %{event: event} do
      team = connected(team(event))
      player = player(event, team)
      {:ok, removed} = RemovedTeam.remove(team)
      player |> Ash.reload!() |> Bingo.assign_team!(team(event).id)
      run_syncs()

      assert :ok = RemovedTeam.restore(removed)
      assert run_syncs() == [{:out, player.discord_user_id}]
    end

    test "when they are moved from a page that is behind", %{event: event} do
      [from, now, to] = for _ <- 1..3, do: connected(team(event))
      stale = player(event, from)
      Bingo.assign_team!(stale, now.id)
      run_syncs()

      Bingo.assign_team!(stale, to.id)
      teams = for job <- all_enqueued(worker: SyncChannelAccessWorker), do: job.args["team_id"]
      assert Enum.sort(teams) == Enum.sort([now.id, to.id])
    end

    test "when they are merged into another participant", %{event: event} do
      target = player(event, team(event))
      source = player(event, connected(team(event)))
      run_syncs()

      {:ok, _merged} = Bingo.merge_participants(target.id, [source.id], team_id: target.team_id)
      assert run_syncs() == [{:out, source.discord_user_id}]
    end
  end

  test "deleting a team remembers a channel the page did not know of", %{event: event} do
    stale = team(event)
    connected(stale)
    {:ok, removed} = RemovedTeam.remove(stale)
    assert removed.team.discord_channel_id == @channel_id
  end

  describe "a channel the team stopped using" do
    setup %{event: event} do
      team = event |> team() |> connected() |> Bingo.note_team_welcome!("55")
      %{team: Bingo.configure_team!(team, %{discord_channel_id: nil})}
    end

    test "is used again rather than making another", %{team: team} do
      assert :ok = create(team)
      refute_received {:discord, :create_channel, _}

      assert %{discord_channel_id: @channel_id, discord_welcome_message_id: "55"} =
               Bingo.get_team!(team.id)
    end

    test "is replaced if it is gone from Discord", %{team: team} do
      Stub.answer(:get_channel, api_error(404))
      Stub.answer(:create_channel, {:ok, %{id: 730_000_000_000_000_000}})
      assert :ok = create(team)

      assert %{discord_channel_id: "730000000000000000", discord_welcome_message_id: nil} =
               Bingo.get_team!(team.id)
    end
  end

  test "a crash while saving does not leave a channel behind", %{event: event} do
    team = Ash.load!(team(event), :event)

    # Raises rather than returning an error, like a lost connection does.
    assert_raise Protocol.UndefinedError, fn -> TeamChannel.create(team, :not_options) end
    assert_received {:discord, :delete_channel, [@channel]}
  end

  describe "deleting one" do
    test "works until something is written in it", %{event: event} do
      team = event |> team() |> connected() |> Bingo.note_team_welcome!("55")

      Stub.answer(:get_channel, {:ok, %{last_message_id: 56}})
      assert {:error, :in_use} = TeamChannel.delete(team)
      refute_received {:discord, :delete_channel, _}

      Stub.answer(:get_channel, {:ok, %{last_message_id: 55}})
      assert {:ok, team} = TeamChannel.delete(team)
      assert_received {:discord, :delete_channel, [@channel]}
      assert %{discord_channel_id: nil, discord_created_channel_id: nil} = team
      assert team.discord_welcome_message_id == nil
    end

    test "is left to its owner if it was typed in", %{event: event} do
      team = team(event, %{discord_channel_id: channel_id()})
      assert {:error, :not_ours} = TeamChannel.delete(team)
      refute_received {:discord, :delete_channel, _}
    end

    test "only forgets one that is gone from Discord already", %{event: event} do
      Stub.answer(:get_channel, api_error(404))

      assert {:ok, %{discord_channel_id: nil}} =
               event |> team() |> connected() |> TeamChannel.delete()

      Stub.answer(:get_channel, api_error(403))
      assert {:error, _reason} = event |> team() |> connected() |> TeamChannel.delete()
    end
  end

  test "undoing the balancing keeps a team that has a channel by now", %{event: event} do
    for _ <- 1..4, do: player_with_stats(event)
    {:ok, balanced} = BalanceTeams.run(event, team_count: 2)
    [kept, _removed] = Bingo.list_teams_for_event!(event.id)
    connected(kept)

    assert :ok = BalanceTeams.undo(balanced)
    assert [%{id: id}] = Bingo.list_teams_for_event!(event.id)
    assert id == kept.id
  end
end
