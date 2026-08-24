defmodule Yabet.Osrs.SyncTest do
  # The Req.Test stub is registered globally, so these run serially.
  use Yabet.DataCase, async: false

  alias Yabet.Osrs
  alias Yabet.WOM.Client

  import Yabet.Fixtures

  # Answers each request in order from `responses`, keyed by {method, path suffix}.
  defp stub(responses) do
    test_pid = self()

    Req.Test.stub(Client, fn conn ->
      send(test_pid, {:request, conn.method, conn.request_path})

      {status, body} =
        Enum.find_value(responses, {404, %{"message" => "not stubbed"}}, fn
          {{method, suffix}, response} ->
            if conn.method == method and String.ends_with?(conn.request_path, suffix) do
              response
            end
        end)

      Req.Test.json(Plug.Conn.put_status(conn, status), body)
    end)
  end

  describe "register_from_wom/1" do
    test "records an account WOM already knows about" do
      stub(%{{"GET", "/players/Zezima"} => {200, wom_player_details()}})

      assert {:ok, account} = Osrs.register_from_wom("Zezima")

      assert account.wom_player_id == 1135
      assert account.username == "zezima"
      assert account.display_name == "Zezima"
      assert account.account_type == :regular
      assert account.combat_level == 70
      assert account.wom_registered_at == ~U[2020-04-22 18:54:52.487000Z]
      assert account.last_synced_at
    end

    test "normalizes whatever a player typed into Discord" do
      stub(%{{"GET", "/players/ZEZIMA_"} => {200, wom_player_details()}})

      assert {:ok, account} = Osrs.register_from_wom("ZEZIMA_")
      assert account.username == "zezima"
    end

    test "asks WOM to look a player up before giving up on them" do
      # WOM only knows players someone has looked up before, so a 404 on the read
      # is not yet a "no such account" -- the POST makes it read the hiscores.
      stub(%{
        {"GET", "/players/Newbie"} => {404, %{"message" => "Player not found."}},
        {"POST", "/players/Newbie"} =>
          {200, wom_player_details(%{"displayName" => "Newbie", "username" => "newbie"})}
      })

      assert {:ok, account} = Osrs.register_from_wom("Newbie")
      assert account.username == "newbie"

      assert_received {:request, "GET", _}
      assert_received {:request, "POST", _}
    end

    test "refuses a name that is not on the hiscores at all" do
      stub(%{
        {"GET", "/players/Nope"} => {404, %{"message" => "Player not found."}},
        {"POST", "/players/Nope"} => {404, %{"message" => "Failed to load hiscores."}}
      })

      assert {:error, :not_on_hiscores} = Osrs.register_from_wom("Nope")

      # And nothing was written.
      assert {:ok, []} = Osrs.list_accounts()
    end

    test "seeds a name interval, so the account is usable for a cross-check at once" do
      stub(%{{"GET", "/players/Zezima"} => {200, wom_player_details()}})

      assert {:ok, account} = Osrs.register_from_wom("Zezima")

      # Without this, a submission naming a just-registered player would resolve
      # to nothing.
      assert {:exact, name} = Osrs.resolve_name("Zezima", ~U[2026-08-23 12:00:00.000000Z])
      assert name.osrs_account_id == account.id
      assert name.source == :wom_current
      assert name.valid_from == account.wom_registered_at
      assert name.valid_to == nil

      # Left unsynced on purpose, so the name worker picks it up and fills in the
      # real rename history.
      refute account.names_synced_at
    end

    test "re-registering an account does not open a second name interval" do
      stub(%{{"GET", "/players/Zezima"} => {200, wom_player_details()}})

      assert {:ok, account} = Osrs.register_from_wom("Zezima")
      assert {:ok, _} = Osrs.register_from_wom("Zezima")

      assert {:ok, names} = Osrs.names_for_account(account.id)
      assert length(names) == 1
    end

    test "a rate limit is worth retrying, so it comes back as itself" do
      stub(%{{"GET", "/players/Zezima"} => {429, %{"message" => "Too many requests"}}})

      assert {:error, {:rate_limited, _}} = Osrs.register_from_wom("Zezima")
    end
  end

  describe "snapshots" do
    test "the latest snapshot is stored whole, with headline numbers extracted" do
      stub(%{{"GET", "/players/Zezima"} => {200, wom_player_details()}})

      {:ok, account} = Osrs.register_from_wom("Zezima")

      assert {:ok, snapshot} = Osrs.current_snapshot(account.id)

      assert snapshot.wom_snapshot_id == 555_001
      assert snapshot.captured_at == ~U[2026-08-23 12:00:00.000000Z]
      assert snapshot.valid_from == snapshot.captured_at
      assert snapshot.valid_to == nil

      # Extracted for the review page.
      assert snapshot.overall_experience == 27_957_906
      assert snapshot.total_level == 1466
      assert Decimal.equal?(snapshot.ehp, Decimal.from_float(111.43204))

      # And the whole payload is still there, so a metric nobody thought about
      # today is still answerable tomorrow.
      assert snapshot.data["skills"]["overall"]["rank"] == 1_619_928
      assert snapshot.data["bosses"]["zulrah"]["kills"] == -1
    end

    test "re-syncing the same WOM snapshot changes nothing" do
      stub(%{{"GET", "/players/Zezima"} => {200, wom_player_details()}})

      {:ok, account} = Osrs.register_from_wom("Zezima")
      {:ok, [_one]} = Osrs.list_snapshots(account.id)

      # WOM only takes a new snapshot when something changed, so a poll that runs
      # more often than the player plays sees the same id repeatedly.
      stub(%{{"GET", "/players/id/1135"} => {200, wom_player_details()}})
      assert {:ok, _} = Osrs.sync_account(account)

      assert {:ok, [_still_one]} = Osrs.list_snapshots(account.id)
    end

    test "a newer snapshot closes the interval of the one before it" do
      stub(%{{"GET", "/players/Zezima"} => {200, wom_player_details()}})
      {:ok, account} = Osrs.register_from_wom("Zezima")

      later =
        wom_snapshot(%{
          "id" => 555_002,
          "createdAt" => "2026-08-24T12:00:00.000Z",
          "data" => %{
            "skills" => %{
              "overall" => %{
                "metric" => "overall",
                "experience" => 28_000_000,
                "rank" => 1,
                "level" => 1467
              }
            },
            "bosses" => %{},
            "activities" => %{},
            "computed" => %{}
          }
        })

      stub(%{
        {"GET", "/players/id/1135"} => {200, wom_player_details(%{"latestSnapshot" => later})}
      })

      assert {:ok, _} = Osrs.sync_account(account)

      assert {:ok, [newest, previous]} = Osrs.list_snapshots(account.id)

      assert newest.wom_snapshot_id == 555_002
      assert newest.valid_to == nil
      # Adjacent, so a point-in-time lookup lands in exactly one of them.
      assert previous.valid_to == newest.valid_from
    end

    test "WOM's -1 snapshot sentinel does not block other accounts" do
      # WOM sends id -1 when the payload is a live hiscores read it has not
      # persisted. Treated as a real id, the first account to arrive claims it
      # globally and every later account looks already-recorded -- which silently
      # left 43 of 44 accounts with no stats at all.
      unsaved = wom_snapshot(%{"id" => -1})

      stub(%{
        {"GET", "/players/First"} =>
          {200,
           wom_player_details(%{
             "id" => 1,
             "username" => "first",
             "displayName" => "First",
             "latestSnapshot" => unsaved
           })}
      })

      {:ok, first} = Osrs.register_from_wom("First")

      stub(%{
        {"GET", "/players/Second"} =>
          {200,
           wom_player_details(%{
             "id" => 2,
             "username" => "second",
             "displayName" => "Second",
             "latestSnapshot" => Map.put(unsaved, "createdAt", "2026-08-23T13:00:00.000Z")
           })}
      })

      {:ok, second} = Osrs.register_from_wom("Second")

      assert {:ok, %{wom_snapshot_id: nil}} = Osrs.current_snapshot(first.id)
      assert {:ok, %{wom_snapshot_id: nil}} = Osrs.current_snapshot(second.id)
    end

    test "a sentinel snapshot is still deduplicated per account and capture time" do
      unsaved = wom_snapshot(%{"id" => -1})

      stub(%{
        {"GET", "/players/Zezima"} => {200, wom_player_details(%{"latestSnapshot" => unsaved})}
      })

      {:ok, account} = Osrs.register_from_wom("Zezima")

      stub(%{
        {"GET", "/players/id/1135"} => {200, wom_player_details(%{"latestSnapshot" => unsaved})}
      })

      assert {:ok, _} = Osrs.sync_account(account)

      assert {:ok, [_only_one]} = Osrs.list_snapshots(account.id)
    end

    test "an unranked metric is nil in the extracted columns, not -1" do
      snapshot =
        wom_snapshot(%{
          "data" => %{
            "skills" => %{
              "overall" => %{
                "metric" => "overall",
                "experience" => -1,
                "rank" => -1,
                "level" => -1
              }
            },
            "bosses" => %{},
            "activities" => %{},
            "computed" => %{}
          }
        })

      stub(%{
        {"GET", "/players/Unranked"} =>
          {200,
           wom_player_details(%{
             "latestSnapshot" => snapshot,
             "username" => "unranked",
             "displayName" => "Unranked"
           })}
      })

      {:ok, account} = Osrs.register_from_wom("Unranked")
      {:ok, stored} = Osrs.current_snapshot(account.id)

      assert stored.overall_experience == nil
      assert stored.total_level == nil
      # But the raw payload keeps WOM's own convention.
      assert stored.data["skills"]["overall"]["experience"] == -1
    end

    test "point-in-time lookup finds the snapshot in force at a given moment" do
      stub(%{{"GET", "/players/Zezima"} => {200, wom_player_details()}})
      {:ok, account} = Osrs.register_from_wom("Zezima")

      # Before we have any snapshot at all.
      assert {:ok, nil} = Osrs.snapshot_at(account.id, ~U[2026-08-01 00:00:00.000000Z])
      # After it was captured.
      assert {:ok, %{wom_snapshot_id: 555_001}} =
               Osrs.snapshot_at(account.id, ~U[2026-08-23 18:00:00.000000Z])
    end
  end

  describe "sync_name_history/1" do
    test "builds intervals and marks the account as name-synced" do
      stub(%{{"GET", "/players/Zezima"} => {200, wom_player_details()}})
      {:ok, account} = Osrs.register_from_wom("Zezima")

      refute account.names_synced_at

      stub(%{
        {"GET", "/players/zezima/names"} =>
          {200,
           [
             wom_name_change(%{
               "oldName" => "Zezima Old",
               "newName" => "Zezima",
               "resolvedAt" => "2024-01-01T00:00:00.000Z"
             })
           ]}
      })

      assert {:ok, names} = Osrs.sync_name_history(account)
      assert length(names) == 2

      assert Osrs.get_account!(account.id).names_synced_at
    end

    test "rebuilds rather than appends, so a revised list does not overlap itself" do
      stub(%{{"GET", "/players/Zezima"} => {200, wom_player_details()}})
      {:ok, account} = Osrs.register_from_wom("Zezima")

      # `newName` matches the account's current display name, so the history is
      # exactly two intervals and nothing has to be inferred.
      change = %{"id" => 1, "oldName" => "Zezima Old", "newName" => "Zezima"}

      first = [wom_name_change(Map.put(change, "resolvedAt", "2024-01-01T00:00:00.000Z"))]
      stub(%{{"GET", "/players/zezima/names"} => {200, first}})
      {:ok, _} = Osrs.sync_name_history(account)

      # WOM revises: the change actually resolved later than it first said. An
      # append would leave the old interval overlapping the new one.
      revised = [wom_name_change(Map.put(change, "resolvedAt", "2025-06-01T00:00:00.000Z"))]
      stub(%{{"GET", "/players/zezima/names"} => {200, revised}})

      assert {:ok, names} = Osrs.sync_name_history(account)
      assert length(names) == 2
      assert {:ok, all} = Osrs.names_for_account(account.id)
      assert length(all) == 2
    end
  end
end
