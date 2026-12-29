defmodule Yabet.Workers.PostBoardUpdateWorkerTest do
  use Yabet.DataCase, async: true
  use Oban.Testing, repo: Yabet.Repo

  alias Yabet.Bingo
  alias Yabet.Discord.Api.Stub
  alias Yabet.Workers.BoardUpdateDispatchWorker
  alias Yabet.Workers.PostBoardUpdateWorker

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
          starts_at: DateTime.add(DateTime.utc_now(), -(2 * 24 * 60 + 5), :minute),
          discord_channel_id: channel_id(),
          board_updates: true
        },
        attrs
      )
    )
  end

  defp args(event, attrs \\ %{}) do
    Map.merge(%{event_id: event.id, day: 2, page: 0}, attrs)
  end

  describe "the dispatcher" do
    test "queues an update once, however often it looks" do
      event = playing()
      team(event)

      for _ <- 1..3, do: assert(:ok = perform_job(BoardUpdateDispatchWorker, %{}))

      assert [job] = all_enqueued(worker: PostBoardUpdateWorker)
      assert job.args["event_id"] == event.id
      assert job.args["day"] == 2
    end

    test "does not repeat an update when the event's dates are corrected" do
      event = playing()
      team(event)
      assert :ok = perform_job(BoardUpdateDispatchWorker, %{})

      later = Bingo.update_event!(event, %{starts_at: DateTime.add(event.starts_at, 3, :minute)})
      assert :ok = perform_job(BoardUpdateDispatchWorker, %{})
      assert [_only] = all_enqueued(worker: PostBoardUpdateWorker)

      # But an event that is extended after its last update gets another last one.
      for minutes <- [-90, -65] do
        Bingo.update_event!(later, %{ends_at: DateTime.add(DateTime.utc_now(), minutes, :minute)})
        assert :ok = perform_job(BoardUpdateDispatchWorker, %{})
      end

      days = [worker: PostBoardUpdateWorker] |> all_enqueued() |> Enum.map(& &1.args["day"])
      assert Enum.sort(days) == [2, "final", "final"]
    end

    test "follows a cron expression, in its own timezone" do
      now = DateTime.utc_now()
      {:ok, local} = Yabet.Timezone.to_zone(DateTime.add(now, -2, :minute), "Asia/Tokyo")

      event =
        playing(%{
          board_updates_cron: "#{local.minute} #{local.hour} * * *",
          board_updates_timezone: "Asia/Tokyo",
          # Two minutes short of a second day by the time of the update.
          starts_at: DateTime.add(now, -48 * 60, :minute)
        })

      team(event)

      for _ <- 1..2, do: assert(:ok = perform_job(BoardUpdateDispatchWorker, %{}))
      # Correcting the start makes it day 3, but it is still the same update.
      Bingo.update_event!(event, %{starts_at: DateTime.add(event.starts_at, -10, :minute)})
      assert :ok = perform_job(BoardUpdateDispatchWorker, %{})

      assert [%{args: %{"day" => 2, "key" => at}}] = all_enqueued(worker: PostBoardUpdateWorker)
      assert {:ok, at, 0} = DateTime.from_iso8601(at)
      assert DateTime.diff(now, at) in 60..180
    end

    test "leaves out events that did not ask, are over, or have no teams" do
      now = DateTime.utc_now()

      for attrs <- [
            %{board_updates: false},
            %{status: :finished},
            %{status: :draft},
            %{ends_at: DateTime.add(now, -121, :minute)},
            # Over, but the last gains are still to come.
            %{ends_at: DateTime.add(now, -30, :minute)},
            %{starts_at: DateTime.add(now, -30, :hour)}
          ],
          do: attrs |> playing() |> team()

      playing()

      assert :ok = perform_job(BoardUpdateDispatchWorker, %{})
      assert all_enqueued(worker: PostBoardUpdateWorker) == []
    end

    test "sends the last one after the end date, and splits up many teams" do
      event = playing(%{ends_at: DateTime.add(DateTime.utc_now(), -61, :minute)})
      for n <- 1..11, do: team(event, %{team_name: "Team #{n}"})

      assert :ok = perform_job(BoardUpdateDispatchWorker, %{})
      jobs = all_enqueued(worker: PostBoardUpdateWorker)
      assert jobs |> Enum.map(& &1.args["page"]) |> Enum.sort() == [0, 1]

      for job <- jobs, do: board_exists(event) && perform_job(PostBoardUpdateWorker, job.args)
      assert_received {:discord, :create_message, [_channel, %{embeds: first, content: content}]}
      assert_received {:discord, :create_message, [_channel, %{embeds: second}]}
      assert content =~ "is over"
      assert (first ++ second) |> Enum.map(& &1.title) |> Enum.uniq() |> length() == 11
    end

    defp board_exists(event), do: Bingo.board_for_event!(event.id) || board(event)
  end

  describe "posting" do
    test "shows every team's board, the leader first, with a link to the page" do
      event = playing()
      team(event, %{team_name: "Behind"})
      ahead = team(event, %{team_name: "Leading"})
      [tile | _rest] = board(event).tiles
      Bingo.force_complete_tile!(tile.id, ahead.id)

      assert :ok = perform_job(PostBoardUpdateWorker, args(event))

      assert_received {:discord, :create_message, [channel, message]}
      assert channel == String.to_integer(channel_id())
      assert message.content =~ "**Summer**, day 2"
      assert message.content =~ "/boards/#{event.id}"
      assert [%{title: "Leading"} = leading, %{title: "Behind"}] = message.embeds
      assert leading.description == "1 of 9 tiles, 1 point"

      assert [%{name: name, body: <<0x89, "PNG", _rest::binary>>}, _behind] = message.files
      assert leading.image.url == "attachment://#{name}"
      # Discord merges embeds that link to the same place.
      assert message.embeds |> Enum.map(& &1.url) |> Enum.uniq() |> length() == 2
    end

    test "stops when there is nothing to post, or nowhere" do
      ready = fn attrs ->
        event = playing(attrs)
        team(event)
        board(event)
        event
      end

      boardless = playing()
      team(boardless)

      for {event, reason} <- [
            {ready.(%{board_updates: false}), :turned_off},
            {ready.(%{status: :finished}), :not_running},
            {ready.(%{status: :draft}), :not_running},
            {boardless, :no_board}
          ] do
        assert {:cancel, ^reason} = perform_job(PostBoardUpdateWorker, args(event))
      end

      assert {:cancel, {:missing_channel, _}} =
               perform_job(PostBoardUpdateWorker, args(ready.(%{discord_channel_id: nil})))

      gone = args(ready.(%{}), %{event_id: Ash.UUID.generate()})
      assert {:cancel, :event_not_found} = perform_job(PostBoardUpdateWorker, gone)
      refute_received {:discord, :create_message, _}
    end
  end
end
