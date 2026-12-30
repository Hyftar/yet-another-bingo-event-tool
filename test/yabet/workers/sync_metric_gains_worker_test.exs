defmodule Yabet.Workers.SyncMetricGainsWorkerTest do
  use Yabet.DataCase, async: true
  use Oban.Testing, repo: Yabet.Repo

  alias Yabet.Bingo
  alias Yabet.Bingo.TeamMetricGain
  alias Yabet.Workers.SyncMetricGainsDispatchWorker
  alias Yabet.Workers.SyncMetricGainsWorker

  import Yabet.Fixtures

  defp metric_goal(event, metric) do
    parent = event.id |> Bingo.board_for_event!(load: [tiles: [:requirements]])
    parent = parent.tiles |> hd() |> root()
    Bingo.add_metric_goal!(%{parent_id: parent.id, metric: metric, target: 100})
  end

  test "queues a finished event's metrics when asked for that event" do
    finished = event(%{status: :finished, wom_competition_id: 2})
    board(finished)
    metric_goal(finished, "vorkath")

    assert :ok = perform_job(SyncMetricGainsDispatchWorker, %{event_id: finished.id})

    assert_enqueued(worker: SyncMetricGainsWorker, args: %{event_id: finished.id})
  end

  test "queues one job however many the metrics, for events that are in play" do
    event = event(%{wom_competition_id: 1})
    board(event)
    for metric <- ["zulrah", "zulrah", "mining"], do: metric_goal(event, metric)

    finished = event(%{status: :finished, wom_competition_id: 2})
    board(finished)
    metric_goal(finished, "vorkath")

    assert :ok = perform_job(SyncMetricGainsDispatchWorker, %{})

    assert [%{args: args}] = all_enqueued(worker: SyncMetricGainsWorker)
    assert args == %{"event_id" => event.id}
  end

  test "queues nothing for a board without metric goals" do
    board(event(%{wom_competition_id: 1}))

    assert :ok = perform_job(SyncMetricGainsDispatchWorker, %{})
    refute_enqueued(worker: SyncMetricGainsWorker)
  end

  @tag :capture_log
  test "queues nothing without a competition to read" do
    event = event()
    board(event)
    metric_goal(event, "zulrah")

    assert :ok = perform_job(SyncMetricGainsDispatchWorker, %{})
    refute_enqueued(worker: SyncMetricGainsWorker)
  end

  describe "with metric goals" do
    setup do
      event = event(%{wom_competition_id: 42, max_accounts_per_participant: 2})
      board(event)
      for metric <- ["zulrah", "mining"], do: metric_goal(event, metric)

      team = team(event)
      player = participant(event, %{team_id: team.id})
      accounts = for _n <- 1..2, do: account()
      Enum.each(accounts, &Bingo.register_account(player.id, &1.id))

      %{event: event, team: team, accounts: accounts}
    end

    test "adds up each team's players in every metric, with one request", context do
      %{event: event, team: team, accounts: [first, second]} = context
      idle = team(event, %{team_name: "Idle"})
      test_pid = self()

      Req.Test.stub(Yabet.WOM.Client, fn conn ->
        send(test_pid, {:request, conn.request_path, conn.query_string})

        Req.Test.json(conn, %{
          "participations" => [
            # Not on a team, so what is missing here does not matter.
            %{"player" => %{"id" => -5}},
            participation(first, %{"mining" => 1_000, "zulrah" => 30}),
            participation(second, %{"mining" => 500, "zulrah" => 12})
          ]
        })
      end)

      args = %{event_id: event.id}
      assert :ok = perform_job(SyncMetricGainsWorker, args)

      assert_received {:request, "/v2/competitions/42", "metrics=mining&metrics=zulrah"}
      refute_received {:request, _path, _query}

      # Again, to see that it replaces what is there.
      assert :ok = perform_job(SyncMetricGainsWorker, args)

      assert gains() == %{
               {team.id, "mining"} => 1_500,
               {team.id, "zulrah"} => 42,
               {idle.id, "mining"} => 0,
               {idle.id, "zulrah"} => 0
             }
    end

    test "leaves what is recorded alone when WOM leaves out a metric", context do
      %{event: event, team: team, accounts: [first, _second]} = context

      for metric <- ["zulrah", "mining"] do
        Bingo.record_metric_gain!(%{
          event_id: event.id,
          team_id: team.id,
          metric: metric,
          gained: 7
        })
      end

      Req.Test.stub(Yabet.WOM.Client, fn conn ->
        Req.Test.json(conn, %{"participations" => [participation(first, %{"mining" => 1_000})]})
      end)

      assert {:error, {:missing_gains, "zulrah"}} =
               perform_job(SyncMetricGainsWorker, %{event_id: event.id})

      assert gains() == %{{team.id, "mining"} => 7, {team.id, "zulrah"} => 7}
    end

    @tag :capture_log
    test "gives up on a competition that does not exist, and retries an outage", context do
      args = %{event_id: context.event.id}

      Req.Test.stub(Yabet.WOM.Client, &Plug.Conn.send_resp(&1, 404, "gone"))
      assert {:cancel, _reason} = perform_job(SyncMetricGainsWorker, args)

      Req.Test.stub(Yabet.WOM.Client, &Plug.Conn.send_resp(&1, 502, "down"))
      assert {:error, _reason} = perform_job(SyncMetricGainsWorker, args)
    end
  end

  # With the total WOM puts first when it is asked for several metrics.
  defp participation(account, gains) do
    total = gains |> Map.values() |> Enum.sum()

    %{
      "player" => %{"id" => account.wom_player_id, "displayName" => "Renamed since"},
      "deltas" =>
        for {metric, gained} <- [{"total", total} | Map.to_list(gains)] do
          %{"metric" => metric, "values" => %{"gained" => gained, "start" => 0, "end" => gained}}
        end
    }
  end

  defp gains do
    TeamMetricGain |> Ash.read!() |> Map.new(&{{&1.team_id, &1.metric}, &1.gained})
  end
end
