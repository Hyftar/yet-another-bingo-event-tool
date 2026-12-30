defmodule Yabet.Workers.RefreshAccountWorkerTest do
  use Yabet.DataCase, async: true
  use Oban.Testing, repo: Yabet.Repo

  alias Yabet.Bingo
  alias Yabet.Bingo.RosterNotifier
  alias Yabet.Osrs
  alias Yabet.WOM.Client
  alias Yabet.Workers.RefreshAccountWorker
  alias Yabet.Workers.SyncActivityWorker

  import Yabet.Fixtures

  defp stub(fun),
    do: Req.Test.stub(Client, fn conn -> fun.(conn, conn.method, conn.request_path) end)

  defp json(conn, status \\ 200, body),
    do: conn |> Plug.Conn.put_status(status) |> Req.Test.json(body)

  defp run(account), do: perform_job(RefreshAccountWorker, %{osrs_account_id: account.id})

  defp zezima(attrs \\ %{}) do
    account(Map.merge(%{wom_player_id: 1135, username: "zezima", display_name: "Zezima"}, attrs))
  end

  test "makes WOM read the hiscores, stores the stats and tells the event" do
    account = zezima()
    event = event()
    {:ok, _} = Bingo.register_account(participant(event).id, account.id)
    RosterNotifier.subscribe(event.id)
    stub(fn conn, "POST", "/v2/players/zezima" -> json(conn, wom_player_details()) end)

    assert :ok = run(account)
    assert Osrs.current_snapshot!(account.id).total_level == 1466
    assert_enqueued(worker: SyncActivityWorker, args: %{osrs_account_id: account.id})
    assert_received :roster_changed
  end

  test "asks nothing about an account WOM has just updated, but says it is there" do
    account = account_with_stats()
    event = event()
    {:ok, _} = Bingo.register_account(participant(event).id, account.id)
    RosterNotifier.subscribe(event.id)

    Osrs.Account
    |> Ash.Changeset.for_create(:upsert_from_wom, %{
      wom_player_id: account.wom_player_id,
      username: account.username,
      display_name: account.display_name,
      wom_updated_at: DateTime.utc_now()
    })
    |> Ash.create!()

    stub(fn _conn, method, path -> flunk("unexpected #{method} #{path}") end)
    assert :ok = run(account)
    assert_received :roster_changed
  end

  test "reads by id when the name now belongs to somebody else, or to nobody" do
    account = zezima()

    no = %{"message" => "no"}

    for answer <- [{200, wom_player_details(%{"id" => 99})}, {400, no}, {403, no}] do
      stub(fn
        conn, "POST", _path ->
          json(conn, elem(answer, 0), elem(answer, 1))

        conn, "GET", "/v2/players/id/1135" ->
          json(conn, wom_player_details(%{"username" => "moved"}))
      end)

      assert :ok = run(account)
      assert Osrs.get_account!(account.id).username == "moved"
      assert [_only_one] = Osrs.list_accounts!()
    end
  end

  test "waits out a rate limit, retries an outage and gives up on a lost cause" do
    account = zezima()

    stub(fn conn, _, _ -> json(conn, 429, %{"message" => "slow down"}) end)
    assert {:snooze, 60} = run(account)

    stub(fn conn, _, _ -> json(conn, 500, %{"message" => "oops"}) end)
    assert {:error, _reason} = run(account)

    ExUnit.CaptureLog.capture_log(fn ->
      stub(fn conn, _, _ -> json(conn, 404, %{"message" => "gone"}) end)
      assert {:cancel, _reason} = run(account)

      stub(fn conn, _, _ -> json(conn, 403, %{"message" => "opted out"}) end)
      assert {:cancel, _reason} = run(account)
    end)

    assert {:cancel, _reason} = run(%{id: Ash.UUID.generate()})
  end

  test "queues every account still playing in an event, once" do
    event = event()
    player_with_stats(event)
    player_with_stats(event)
    player_with_stats(event, %{}, %{status: :withdrawn})

    assert RefreshAccountWorker.enqueue_event(event.id) == 2
    assert RefreshAccountWorker.enqueue_event(event.id) == 2
    assert length(all_enqueued(worker: RefreshAccountWorker)) == 2
  end
end
