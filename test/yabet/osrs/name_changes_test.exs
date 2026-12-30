defmodule Yabet.Osrs.NameChangesTest do
  # The Req.Test stub is registered globally, so these run serially.
  use Yabet.DataCase, async: false

  alias Yabet.Osrs
  alias Yabet.Osrs.NameChanges
  alias Yabet.WOM.Client

  import Yabet.Fixtures

  setup do
    %{account: known("Zezima")}
  end

  # With the name history an account gets when it is registered.
  defp known(name) do
    account = account(%{wom_player_id: 1135, username: String.downcase(name), display_name: name})

    Osrs.AccountName
    |> Ash.Changeset.for_create(:create, %{
      osrs_account_id: account.id,
      username: account.username,
      display_name: name,
      valid_from: account.wom_registered_at,
      source: :wom_current
    })
    |> Ash.create!()

    account
  end

  defp stub(responses) do
    test_pid = self()

    Req.Test.stub(Client, fn conn ->
      send(test_pid, {:request, conn.method, conn.request_path, conn.body_params})

      responses =
        Map.put_new(responses, {"GET", "/v2/players/id/1135"}, {200, wom_player_details()})

      {status, body} =
        Map.get(responses, {conn.method, conn.request_path}, {404, %{"message" => "not stubbed"}})

      Req.Test.json(Plug.Conn.put_status(conn, status), body)
    end)
  end

  describe "list/1" do
    test "has every status, and leaves out other players with a similar name", %{account: account} do
      pending =
        wom_name_change(%{
          "id" => 3,
          "status" => "pending",
          "resolvedAt" => nil,
          "newName" => "Bob",
          "reviewContext" => %{"reason" => "total_level_too_low", "minTotalLevel" => 700}
        })

      denied = wom_name_change(%{"id" => 2, "status" => "denied", "newName" => "Bab"})
      somebody_else = wom_name_change(%{"playerId" => 9, "oldName" => "Zezima2"})
      stub(%{{"GET", "/v2/names"} => {200, [pending, somebody_else, denied]}})

      assert {:ok, [first, second]} = NameChanges.list(account)
      assert %{id: 3, status: :pending, reason: "total_level_too_low", resolved_at: nil} = first
      assert %{id: 2, status: :denied, new_name: "Bab", reason: nil} = second

      # The names we have are right, so there is no need to read them again.
      refute_received {:request, "GET", "/v2/players/zezima/names", _body}
    end

    test "records an approved rename we have not heard of", %{account: account} do
      change = wom_name_change(%{"newName" => "Bob"})
      details = wom_player_details(%{"username" => "bob", "displayName" => "Bob"})

      stub(%{
        {"GET", "/v2/names"} => {200, [change]},
        {"GET", "/v2/players/id/1135"} => {200, details},
        {"GET", "/v2/players/bob/names"} => {200, [change]}
      })

      assert {:ok, [%{status: :approved}]} = NameChanges.list(account)

      assert %{display_name: "Bob", names: names} = Osrs.get_account!(account.id, load: [:names])
      assert Enum.map(names, & &1.display_name) == ["Zezima", "Bob"]
    end

    test "records a change of capitals too", %{account: account} do
      change = wom_name_change(%{"newName" => "ZEZIMA"})

      stub(%{
        {"GET", "/v2/names"} => {200, [change]},
        {"GET", "/v2/players/id/1135"} => {200, wom_player_details(%{"displayName" => "ZEZIMA"})},
        {"GET", "/v2/players/zezima/names"} => {200, [change]}
      })

      assert {:ok, [_change]} = NameChanges.list(account)
      assert Osrs.get_account!(account.id).display_name == "ZEZIMA"
    end

    test "still lists them when the past names cannot be read", %{account: account} do
      details = wom_player_details(%{"username" => "bob", "displayName" => "Bob"})

      stub(%{
        {"GET", "/v2/names"} => {200, [wom_name_change(%{"newName" => "Bob"})]},
        {"GET", "/v2/players/id/1135"} => {200, details}
      })

      ExUnit.CaptureLog.capture_log(fn ->
        assert {:ok, [%{new_name: "Bob"}]} = NameChanges.list(account)
      end)
    end

    test "does not miss a pending one behind a page of similar names", %{account: account} do
      crowd = for id <- 1..50, do: wom_name_change(%{"id" => id, "playerId" => 9})
      pending = wom_name_change(%{"id" => 99, "status" => "pending", "resolvedAt" => nil})

      Req.Test.stub(Client, fn conn ->
        conn = Plug.Conn.fetch_query_params(conn)

        body =
          case {conn.request_path, conn.query_params} do
            {"/v2/names", %{"status" => "pending"}} -> [pending]
            {"/v2/names", _params} -> crowd
            _account -> wom_player_details()
          end

        Req.Test.json(conn, body)
      end)

      assert {:ok, [%{id: 99, status: :pending}]} = NameChanges.list(account)
    end

    test "says when WOM does not answer", %{account: account} do
      stub(%{{"GET", "/v2/names"} => {500, %{"message" => "Oops"}}})
      assert {:error, {:server_error, 500, "Oops"}} = NameChanges.list(account)
    end
  end

  describe "submit/2" do
    test "sends the name we know and the new one", %{account: account} do
      stub(%{{"POST", "/v2/names"} => {201, wom_name_change()}})
      assert :ok = NameChanges.submit(account, " Bob The_1 ")
      assert_received {:request, "POST", "/v2/names", body}
      assert body == %{"oldName" => "Zezima", "newName" => "Bob The_1"}
    end

    test "does not bother WOM with what cannot be a name", %{account: account} do
      stub(%{})

      for name <- ["", "   ", "thirteen char", "Bob!", "-Bob", "Bob\nX", "Zoé"] do
        assert {:error, :invalid_name} = NameChanges.submit(account, name)
      end

      refute_received {:request, _method, _path, _body}
      assert {:error, :same_name} = NameChanges.submit(account, "Zezima")
      refute_received {:request, "POST", _path, _body}
    end

    test "passes on why WOM refused, and does not retry", %{account: account} do
      stub(%{
        {"POST", "/v2/names"} => {400, %{"message" => "Player 'Zezima' is not tracked yet."}}
      })

      assert {:error, {:bad_request, message}} = NameChanges.submit(account, "Bob")
      assert message =~ "not tracked"
      assert_received {:request, "POST", _path, _body}
      refute_received {:request, "POST", _path, _body}
    end

    test "sends nothing when the name is somebody else's by now", %{account: account} do
      moved = wom_player_details(%{"username" => "archive1", "displayName" => "archive1"})
      stub(%{{"GET", "/v2/players/id/1135"} => {200, moved}})

      ExUnit.CaptureLog.capture_log(fn ->
        assert {:error, :name_moved} = NameChanges.submit(account, "Bob")
      end)

      refute_received {:request, "POST", _path, _body}
    end

    test "sends nothing when the account cannot be checked", %{account: account} do
      stub(%{{"GET", "/v2/players/id/1135"} => {500, %{"message" => "Oops"}}})
      assert {:error, {:server_error, 500, "Oops"}} = NameChanges.submit(account, "Bob")
      refute_received {:request, "POST", _path, _body}
    end
  end
end
