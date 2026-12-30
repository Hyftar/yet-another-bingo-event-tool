defmodule Yabet.Workers.SyncActivityWorkerTest do
  use Yabet.DataCase, async: true
  use Oban.Testing, repo: Yabet.Repo

  alias Yabet.Bingo
  alias Yabet.Bingo.RosterNotifier
  alias Yabet.Osrs
  alias Yabet.WOM.Client
  alias Yabet.Workers.SyncActivityWorker

  import Yabet.Fixtures

  defp run(account), do: perform_job(SyncActivityWorker, %{osrs_account_id: account.id})

  defp answer(status \\ 200, body) do
    Req.Test.stub(Client, &(&1 |> Plug.Conn.put_status(status) |> Req.Test.json(body)))
  end

  defp reading(days_ago, value) do
    at = DateTime.add(DateTime.utc_now(), -days_ago, :day)
    %{"date" => DateTime.to_iso8601(at), "value" => value, "rank" => 1}
  end

  test "saves the days, tells the event, and does not ask again within the hour" do
    account = account(%{username: "iron man"})
    event = event()
    {:ok, _} = Bingo.register_account(participant(event).id, account.id)
    RosterNotifier.subscribe(event.id)
    test = self()

    Req.Test.stub(Client, fn conn ->
      send(test, {:asked, conn.request_path, Plug.Conn.fetch_query_params(conn).query_params})
      Req.Test.json(conn, [reading(0, 7), reading(1, 5), reading(3, 5)])
    end)

    assert :ok = run(account)
    assert_received {:asked, "/v2/players/iron%20man/snapshots/timeline", params}
    assert %{"metric" => "overall", "startDate" => from, "endDate" => _now} = params
    assert {:ok, from, 0} = DateTime.from_iso8601(from)
    assert DateTime.to_date(from) == Date.add(Date.utc_today(), -30)
    assert_received :roster_changed

    today = Date.utc_today()
    account = Osrs.get_account!(account.id)
    assert account.active_days == [today]
    assert account.known_days == [Date.add(today, -2), Date.add(today, -1), today]

    assert :ok = run(account)
    refute_received {:asked, _path, _params}
  end

  test "a stats sync leaves the days alone" do
    account = account(%{wom_player_id: 1135}) |> activity(12)
    Req.Test.stub(Client, &Req.Test.json(&1, wom_player_details()))

    assert {:ok, _account} = Osrs.sync_account(account)
    assert length(Osrs.get_account!(account.id).active_days) == 12
  end

  test "waits out a rate limit, retries an outage and gives up on a lost cause" do
    account = account()

    answer(429, %{"message" => "slow down"})
    assert {:snooze, 60} = run(account)

    answer(500, %{"message" => "oops"})
    assert {:error, _reason} = run(account)

    ExUnit.CaptureLog.capture_log(fn ->
      answer(404, %{"message" => "gone"})
      assert {:cancel, _reason} = run(account)
    end)

    assert Osrs.get_account!(account.id).activity_synced_at == nil
    assert {:cancel, _reason} = run(%{id: Ash.UUID.generate()})
  end
end
