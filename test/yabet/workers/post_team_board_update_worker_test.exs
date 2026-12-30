defmodule Yabet.Workers.PostTeamBoardUpdateWorkerTest do
  use Yabet.DataCase, async: true
  use Oban.Testing, repo: Yabet.Repo

  alias Yabet.Bingo
  alias Yabet.Discord.Api.Stub
  alias Yabet.Workers.BoardUpdateDispatchWorker
  alias Yabet.Workers.PostBoardUpdateWorker
  alias Yabet.Workers.PostTeamBoardUpdateWorker

  import Yabet.DiscordFixtures
  import Yabet.Fixtures

  setup do
    Stub.setup()
  end

  # Started two days and a few minutes ago, so that an update has just come due.
  defp playing(attrs \\ %{}) do
    event(
      Map.merge(
        %{
          name: "Summer",
          status: :open,
          starts_at: DateTime.add(DateTime.utc_now(), -(2 * 24 * 60 + 5), :minute)
        },
        attrs
      )
    )
  end

  defp with_channel(event, attrs \\ %{}) do
    team(event, Map.merge(%{discord_channel_id: channel_id()}, attrs))
  end

  defp dispatch do
    assert :ok = perform_job(BoardUpdateDispatchWorker, %{})
    [worker: PostTeamBoardUpdateWorker] |> all_enqueued() |> Enum.map(& &1.args)
  end

  defp at(minutes_ago) do
    DateTime.utc_now() |> DateTime.add(-minutes_ago, :minute)
  end

  defp cron(at), do: "#{at.minute} #{at.hour} * * *"

  describe "the dispatcher" do
    test "queues one for each team with a channel that wants it, once" do
      event = playing()
      wants = with_channel(event)
      with_channel(event, %{board_updates: false})
      team(event)

      dispatch()
      id = wants.id
      assert [%{"team_id" => ^id, "day" => 2}] = dispatch()
      # The event's own setting is about the announcement channel.
      assert all_enqueued(worker: PostBoardUpdateWorker) == []
    end

    test "goes by the event's expression, or by the team's own" do
      event =
        playing(%{board_updates_cron: cron(at(2)), board_updates_timezone: "Etc/UTC"})

      follows = with_channel(event)

      with_channel(event, %{
        board_updates_cron: cron(at(120)),
        board_updates_timezone: "Etc/UTC"
      })

      own =
        with_channel(playing(), %{
          board_updates_cron: cron(at(3)),
          board_updates_timezone: "Etc/UTC"
        })

      assert dispatch() |> Enum.map(& &1["team_id"]) |> Enum.sort() ==
               Enum.sort([follows.id, own.id])
    end

    test "does not catch up on what was due before the channel was there" do
      event = playing()
      event |> team() |> Bingo.connect_team_channel!(channel_id())
      event |> team() |> Bingo.configure_team!(%{discord_channel_id: channel_id()})
      assert dispatch() == []
    end

    test "leaves out drafts and events that are over, but not the final boards" do
      for attrs <- [
            %{status: :draft},
            %{status: :finished},
            %{ends_at: at(121)},
            %{ends_at: at(30)}
          ],
          do: attrs |> playing() |> with_channel()

      assert dispatch() == []

      %{ends_at: at(61)} |> playing() |> with_channel()
      assert [%{"day" => "final"}] = dispatch()
    end
  end

  describe "posting" do
    test "shows the team its own board, and nobody else's" do
      event = playing()
      team = with_channel(event, %{team_name: "Grapes"})
      with_channel(event, %{team_name: "Olives"})
      [tile | _rest] = board(event).tiles
      Bingo.force_complete_tile!(tile.id, team.id)

      assert :ok = perform_job(PostTeamBoardUpdateWorker, %{team_id: team.id, day: 2, key: 2})

      assert_received {:discord, :create_message, [channel, message]}
      assert channel == String.to_integer(channel_id())
      assert message.content == "**Summer**, day 2:"
      assert [%{title: "Grapes", url: url, description: "1 of 9 tiles, 1 point"}] = message.embeds
      assert url =~ "/boards/#{event.id}?team=#{team.id}"
      assert [%{body: <<0x89, "PNG", _rest::binary>>}] = message.files

      args = %{team_id: team.id, day: "final", key: 3}
      assert :ok = perform_job(PostTeamBoardUpdateWorker, args)
      assert_received {:discord, :create_message, [_channel, %{content: content}]}
      assert content =~ "is over"
    end

    test "stops when it was turned off, or there is nothing or nowhere to post" do
      ready = fn attrs, team_attrs ->
        event = playing(attrs)
        board(event)
        with_channel(event, team_attrs)
      end

      for {team, reason} <- [
            {ready.(%{}, %{board_updates: false}), :turned_off},
            {ready.(%{status: :finished}, %{}), :not_running},
            {with_channel(playing()), :no_board},
            {%{id: 0}, :team_not_found}
          ] do
        assert {:cancel, ^reason} = post(team)
      end

      assert {:cancel, {:missing_channel, _id}} =
               post(ready.(%{}, %{discord_channel_id: nil}))

      refute_received {:discord, :create_message, _}

      Stub.answer(:create_message, {:error, %{status_code: 404}})
      assert {:cancel, _gone} = post(ready.(%{}, %{}))
      Stub.answer(:create_message, {:error, %{status_code: 500}})
      assert {:error, _reason} = post(ready.(%{}, %{}))
    end

    defp post(team) do
      perform_job(PostTeamBoardUpdateWorker, %{team_id: team.id, day: 2, key: 2})
    end
  end
end
