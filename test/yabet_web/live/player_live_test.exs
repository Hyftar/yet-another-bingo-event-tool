defmodule YabetWeb.PlayerLiveTest do
  # The Req.Test stub for WOM is registered globally, so these run serially.
  use YabetWeb.ConnCase, async: false

  alias Yabet.Bingo
  alias Yabet.WOM.Client

  import Phoenix.LiveViewTest
  import Yabet.AccountsFixtures
  import Yabet.Fixtures

  setup %{conn: conn} do
    event = event(%{name: "Summer Bingo"})
    account = account(%{wom_player_id: 1135, username: "zezima", display_name: "Zezima"})
    participant = participant(event, %{discord_user_id: "1", discord_username: "ana"})
    {:ok, _} = Bingo.register_account(participant.id, account.id)
    stub_changes([])

    %{conn: sign_in(conn, bootstrap_admin()), event: event, account: account}
  end

  defp stub_changes(changes, submit \\ {201, %{}}) do
    test_pid = self()

    Req.Test.stub(Client, fn conn ->
      send(test_pid, {:request, conn.method, conn.body_params})

      {status, body} =
        cond do
          conn.method == "POST" -> submit
          conn.request_path == "/v2/players/id/1135" -> {200, wom_player_details()}
          String.starts_with?(conn.request_path, "/v2/players") -> {200, []}
          true -> {200, changes}
        end

      Req.Test.json(Plug.Conn.put_status(conn, status), body)
    end)
  end

  defp flush_requests do
    receive do
      {:request, _method, _body} -> flush_requests()
    after
      0 -> :ok
    end
  end

  defp open(conn, path \\ ~p"/app/players?player=1") do
    {:ok, live, _html} = live(conn, path)
    render_async(live)
    live
  end

  defp report(live, account, name) do
    live |> element("#account-#{account.id} button", "Report a name change") |> render_click()
    live |> form("#rename-account-#{account.id}", %{new_name: name}) |> render_submit()
    render_async(live)
  end

  test "is only for admins" do
    assert {:error, {:redirect, _to}} = live(build_conn(), ~p"/app/players")
  end

  test "searches, and opens a player from the list", %{conn: conn, event: event} do
    participant(event, %{discord_user_id: "2", discord_username: "ben"})
    live = open(conn, ~p"/app/players")
    assert has_element?(live, "#player-count", "2 players")
    refute has_element?(live, "#player-details")

    live |> form("#player-search", %{q: "zezi"}) |> render_change()
    assert_patch(live, ~p"/app/players?q=zezi")
    assert has_element?(live, "#players-1", "Zezima")
    refute has_element?(live, "#players-2")

    live |> element("#players-1 a") |> render_click()
    assert_patch(live, ~p"/app/players?player=1&q=zezi")
    assert has_element?(live, "#player-details", "Summer Bingo")

    # Searching on does not close it, nor ask WOM about it again.
    render_async(live)
    flush_requests()
    live |> form("#player-search", %{q: "nobody"}) |> render_change()
    assert has_element?(live, "#player-details")
    refute has_element?(live, "#players")
    refute_received {:request, "GET", _body}

    live |> element("#close-player") |> render_click()
    refute has_element?(live, "#player-details")
  end

  test "shows what was unregistered, until somebody else registers it", context do
    {:ok, _} = Bingo.unregister_participant(context.event, "1", force: true)
    account = "#account-#{context.account.id}"
    live = open(context.conn)
    assert has_element?(live, "#{account} .account-registrations", "Unregistered")

    other = participant(context.event, %{discord_user_id: "2", discord_username: "ben"})
    {:ok, _} = Bingo.register_account(other.id, context.account.id)

    live = open(context.conn, ~p"/app/players?player=2")
    refute has_element?(live, "#{account} .account-registrations", "Unregistered")

    live |> element("#{account} .account-others a", "ana") |> render_click()
    assert_patch(live, ~p"/app/players?player=1")
    refute has_element?(live, account)
    assert has_element?(live, "#no-accounts")
  end

  test "copes with whatever is in the URL", %{conn: conn} do
    for query <- ["player=nobody", "page=99", "page=x&q[]=1", "q=%25%00&player[]=1", "player=%00"] do
      live = open(conn, "/app/players?" <> query)
      assert has_element?(live, "#player-count")
      refute has_element?(live, "#player-details")
    end
  end

  test "shows what WOM has been told, and why it is waiting", context do
    stub_changes([
      wom_name_change(%{
        "id" => 7,
        "newName" => "Bob",
        "status" => "pending",
        "resolvedAt" => nil,
        "reviewContext" => %{"reason" => "total_level_too_low"}
      })
    ])

    live = open(context.conn)
    assert has_element?(live, "#name-change-7", "Pending")
    assert has_element?(live, "#name-change-7", "total level is low")
  end

  test "reports a name change", context do
    live = open(context.conn)
    assert has_element?(live, "#player-details", "None have been reported.")

    stub_changes([
      wom_name_change(%{
        "id" => 7,
        "newName" => "Bob",
        "status" => "pending",
        "resolvedAt" => nil
      })
    ])

    report(live, context.account, "Bob")
    assert_received {:request, "POST", %{"oldName" => "Zezima", "newName" => "Bob"}}

    render_async(live)
    assert has_element?(live, "#name-change-7", "Pending")
    refute has_element?(live, "#rename-account-#{context.account.id}")
  end

  test "keeps what was typed when it is refused", context do
    live = open(context.conn)
    report(live, context.account, "Bob!")
    assert has_element?(live, ".rename-error", "1 to 12")
    assert has_element?(live, "#new-name-#{context.account.id}[value='Bob!']")

    stub_changes([], {400, %{"message" => "There's already a similar pending name change."}})
    live |> form("#rename-account-#{context.account.id}", %{new_name: "Bob"}) |> render_submit()
    render_async(live)
    assert has_element?(live, ".rename-error", "similar pending name change")
  end

  test "keeps what is being typed when the page updates", context do
    live = open(context.conn)
    form = "#rename-account-#{context.account.id}"

    live
    |> element("#account-#{context.account.id} button", "Report a name change")
    |> render_click()

    live |> form(form, %{new_name: "Bob"}) |> render_change()
    live |> element("#account-#{context.account.id} button", "Check again") |> render_click()
    render_async(live)
    assert has_element?(live, "#{form} input[value='Bob']")
  end

  test "an answer about one player leaves the form of another alone", context do
    other = account()
    ben = participant(context.event, %{discord_user_id: "2", discord_username: "ben"})
    {:ok, _} = Bingo.register_account(ben.id, other.id)
    test_pid = self()

    live = open(context.conn)

    Req.Test.stub(Client, fn conn ->
      if conn.method == "POST" do
        send(test_pid, {:posting, self()})
        receive do: (:answer -> :ok)
      end

      body =
        case conn.request_path do
          "/v2/players/id/1135" ->
            wom_player_details()

          "/v2/players/id/" <> _other ->
            wom_player_details(%{
              "id" => other.wom_player_id,
              "username" => other.username,
              "displayName" => other.display_name
            })

          _names ->
            []
        end

      Req.Test.json(conn, body)
    end)

    live
    |> element("#account-#{context.account.id} button", "Report a name change")
    |> render_click()

    live |> form("#rename-account-#{context.account.id}", %{new_name: "Bob"}) |> render_submit()
    assert_receive {:posting, task}

    live |> element("#players-2 a") |> render_click()
    live |> element("#account-#{other.id} button", "Report a name change") |> render_click()
    live |> form("#rename-account-#{other.id}", %{new_name: "Ben"}) |> render_change()

    ref = Process.monitor(task)
    send(task, :answer)
    assert_receive {:DOWN, ^ref, :process, ^task, _reason}
    render_async(live)

    assert render(live) =~ "review the new name of Zezima"
    assert has_element?(live, "#rename-account-#{other.id} input[value='Ben']")
  end

  test "only reports accounts of the player on screen", context do
    other = account()
    live = open(context.conn)
    render_submit(live, "submit-rename", %{"account_id" => other.id, "new_name" => "Bob"})
    render_async(live)
    refute_received {:request, "POST", _body}
  end

  test "says when WOM cannot be reached, and asks again when told to", context do
    Req.Test.stub(Client, &Req.Test.transport_error(&1, :econnrefused))

    ExUnit.CaptureLog.capture_log(fn ->
      live = open(context.conn)
      assert has_element?(live, "#player-details", "could not be asked")

      stub_changes([])
      live |> element("#account-#{context.account.id} button", "Check again") |> render_click()
      render_async(live)
      assert has_element?(live, "#player-details", "None have been reported.")
    end)
  end
end
