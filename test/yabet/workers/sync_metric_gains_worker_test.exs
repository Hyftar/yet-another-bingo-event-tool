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

    assert_enqueued(
      worker: SyncMetricGainsWorker,
      args: %{event_id: finished.id, metric: "vorkath"}
    )
  end

  test "queues one job per metric, for events that are in play" do
    event = event(%{wom_competition_id: 1})
    board(event)
    for metric <- ["zulrah", "zulrah", "mining"], do: metric_goal(event, metric)

    finished = event(%{status: :finished, wom_competition_id: 2})
    board(finished)
    metric_goal(finished, "vorkath")

    assert :ok = perform_job(SyncMetricGainsDispatchWorker, %{})

    queued = for job <- all_enqueued(worker: SyncMetricGainsWorker), do: job.args["metric"]
    assert Enum.sort(queued) == ["mining", "zulrah"]
  end

  @tag :capture_log
  test "queues nothing without a competition to read" do
    event = event()
    board(event)
    metric_goal(event, "zulrah")

    assert :ok = perform_job(SyncMetricGainsDispatchWorker, %{})
    refute_enqueued(worker: SyncMetricGainsWorker)
  end

  test "adds up each team's players, matched on WOM id" do
    event = event(%{wom_competition_id: 42, max_accounts_per_participant: 2})
    team = team(event)
    idle = team(event, %{team_name: "Idle"})

    player = participant(event, %{team_id: team.id})
    accounts = for _n <- 1..2, do: account()
    Enum.each(accounts, &Bingo.register_account(player.id, &1.id))

    Req.Test.stub(Yabet.WOM.Client, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.request_path =~ "/competitions/42"
      assert conn.query_params["metric"] == "zulrah"

      players = [{hd(accounts), 30}, {List.last(accounts), 12}]

      participations =
        for {account, gained} <- players do
          %{
            "player" => %{"id" => account.wom_player_id, "displayName" => "Renamed since"},
            "progress" => %{"gained" => gained}
          }
        end

      stranger = %{"player" => %{"id" => -5}, "progress" => %{"gained" => 1_000}}
      Req.Test.json(conn, %{"participations" => [stranger | participations]})
    end)

    args = %{event_id: event.id, metric: "zulrah"}
    assert :ok = perform_job(SyncMetricGainsWorker, args)
    assert :ok = perform_job(SyncMetricGainsWorker, args)

    gains = TeamMetricGain |> Ash.read!() |> Map.new(&{&1.team_id, &1.gained})
    assert gains == %{team.id => 42, idle.id => 0}
  end

  test "gives up on a competition that does not exist, and retries an outage" do
    event = event(%{wom_competition_id: 42})
    args = %{event_id: event.id, metric: "zulrah"}

    Req.Test.stub(Yabet.WOM.Client, &Plug.Conn.send_resp(&1, 404, "gone"))
    assert {:cancel, _reason} = perform_job(SyncMetricGainsWorker, args)

    Req.Test.stub(Yabet.WOM.Client, &Plug.Conn.send_resp(&1, 502, "down"))
    assert {:error, _reason} = perform_job(SyncMetricGainsWorker, args)
  end
end
