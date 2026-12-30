defmodule Yabet.Bingo.PlayerDirectoryTest do
  use Yabet.DataCase, async: true

  alias Yabet.Bingo
  alias Yabet.Bingo.PastRegistration
  alias Yabet.Bingo.PlayerDirectory

  import Yabet.Fixtures

  defp register(event, discord_id, account, attrs \\ %{}) do
    participant =
      Bingo.find_participant!(event.id, discord_id) ||
        participant(event, Map.merge(%{discord_user_id: discord_id}, attrs))

    {:ok, _registration} = Bingo.register_account(participant.id, account.id)
    participant
  end

  defp found(query),
    do: query |> PlayerDirectory.search() |> elem(0) |> Enum.map(& &1.discord_user_id)

  test "keeps an account that was unregistered, next to the ones that stand" do
    event = event(%{name: "Summer", status: :open})
    account = account(%{display_name: "Zezima", username: "zezima"})
    register(event, "1", account, %{discord_username: "ana"})

    assert %{matches: [%{registrations: [%{removed_at: nil, event_name: "Summer"}]}]} =
             PlayerDirectory.get("1")

    assert {:ok, _} = Bingo.unregister_participant(event, "1", force: true)

    assert %{matches: [%{account: %{display_name: "Zezima"}, registrations: [past]}]} =
             PlayerDirectory.get("1")

    assert past.removed_at

    # Back again: what stands comes first.
    register(event, "1", account)
    assert %{matches: [%{registrations: [%{removed_at: nil}, again]}]} = PlayerDirectory.get("1")
    assert again == past
  end

  test "is one player over several events, under the name used last" do
    old = event(%{name: "Old"})
    new = event(%{name: "New"})
    main = account()
    alt = account()

    register(old, "1", main, %{
      discord_username: "old",
      joined_at: ~U[2025-01-01 00:00:00.000000Z]
    })

    register(new, "1", main, %{
      discord_username: "new",
      joined_at: ~U[2026-01-01 00:00:00.000000Z]
    })

    register(event(), "1", alt, %{joined_at: ~U[2026-02-01 00:00:00.000000Z]})

    assert {[player], 1} = PlayerDirectory.search("")
    assert player.discord_username == "new"
    assert length(player.matches) == 2

    both = Enum.find(player.matches, &(&1.account.id == main.id))
    assert both.registrations |> Enum.map(& &1.event_name) |> Enum.sort() == ["New", "Old"]
  end

  describe "an account registered by several players" do
    test "is the last one's, with the others named" do
      event = event()
      account = account(%{username: "zezima"})
      register(event, "1", account, %{discord_username: "ana"})
      {:ok, _} = Bingo.unregister_participant(event, "1", force: true)

      # Until somebody else has it, it stays with whoever did.
      assert %{matches: [_past]} = PlayerDirectory.get("1")
      register(event, "2", account, %{discord_username: "ben"})

      assert %{matches: []} = PlayerDirectory.get("1")
      assert found("zezima") == ["2"]

      assert %{matches: [%{others: [%{discord_user_id: "1", discord_username: "ana"}]}]} =
               PlayerDirectory.get("2")

      # Also once the last one has taken it back.
      {:ok, _} = Bingo.unregister_participant(event, "2", force: true)
      assert %{matches: []} = PlayerDirectory.get("1")
      assert %{matches: [%{account: %{username: "zezima"}}]} = PlayerDirectory.get("2")
      assert found("zezima") == ["2"]
    end

    test "stays with who has it when another registers it by mistake" do
      account = account(%{username: "zezima"})
      register(event(), "1", account)
      other = event()
      register(other, "2", account)
      {:ok, _} = Bingo.unregister_participant(other, "2", force: true)

      assert %{matches: [%{others: [%{discord_user_id: "2"}]}]} = PlayerDirectory.get("1")
      assert %{matches: []} = PlayerDirectory.get("2")
      assert found("zezima") == ["1"]
    end

    test "is the last one's when both still have it, in different events" do
      account = account(%{username: "zezima"})
      register(event(), "1", account)
      register(event(), "2", account)

      assert %{matches: []} = PlayerDirectory.get("1")
      assert %{matches: [_only]} = PlayerDirectory.get("2")
      assert found("zezima") == ["2"]
    end
  end

  test "finds a player by Discord name or id, and by any name of any of their accounts" do
    event = event(%{max_accounts_per_participant: nil})
    account = account(%{display_name: "Lynx Titan", username: "lynx titan"})

    Yabet.Osrs.AccountName
    |> Ash.Changeset.for_create(:create, %{
      osrs_account_id: account.id,
      username: "old cat",
      display_name: "Old Cat",
      valid_from: ~U[2020-01-01 00:00:00.000000Z],
      valid_to: ~U[2021-01-01 00:00:00.000000Z],
      source: :wom_registration
    })
    |> Ash.create!()

    register(event, "123456", account, %{discord_username: "ana_100%"})
    register(event, "2", account(%{username: "alt"}), %{discord_username: "ben"})

    for query <- ["ANA", "ana_1", "100%", "123456", "lynx", "Lynx_T", "old c", " titan "] do
      assert found(query) == ["123456"], "searching for #{inspect(query)}"
    end

    # Not wildcards, and part of an id is not an id.
    for query <- ["b_n", "b%n", "1234", "\\", "nobody"], do: assert(found(query) == [])

    {:ok, _} = Bingo.unregister_participant(event, "123456", force: true)
    assert found("old cat") == ["123456"]
  end

  test "pages in order of name, those without one last" do
    event = event()

    for {id, name} <- [{"1", "Cleo"}, {"2", nil}, {"3", "ana"}, {"4", "Ben"}] do
      participant(event, %{discord_user_id: id, discord_username: name})
    end

    assert {[%{discord_user_id: "3", matches: []}, %{discord_user_id: "4"}], 4} =
             PlayerDirectory.search("", limit: 2)

    assert {[%{discord_user_id: "1"}, %{discord_user_id: "2"}], 4} =
             PlayerDirectory.search("", limit: 2, offset: 2)
  end

  test "leaves out who has no Discord user, and does not trip over them" do
    event = event()
    participant = participant(event, %{discord_user_id: nil})
    account = account(%{display_name: "Legacy", username: "legacy"})
    {:ok, registration} = Bingo.register_account(participant.id, account.id)

    assert PlayerDirectory.search("") == {[], 0}
    assert PlayerDirectory.search("legacy") == {[], 0}
    assert PlayerDirectory.get("nobody") == nil

    assert :ok = Ash.destroy(registration)
    assert Ash.read!(PastRegistration) == []
  end

  test "somebody merged into another player can still be found" do
    event = event()
    ana = register(event, "1", account(%{username: "main"}), %{discord_username: "ana"})
    ben = register(event, "2", account(%{username: "zezima"}), %{discord_username: "ben"})
    {:ok, _} = Bingo.merge_participants(ana.id, [ben.id])

    for query <- ["ben", "2"], do: assert(found(query) == ["2"])
    assert found("zezima") == ["1"]
    assert %{discord_username: "ben", matches: []} = PlayerDirectory.get("2")
  end

  test "a registration that was not deleted after all leaves nothing behind" do
    participant = register(event(), "1", account())
    [registration] = Bingo.list_accounts_for_participant!(participant.id)

    Ash.transact(Bingo.ParticipantAccount, fn ->
      Ash.destroy!(registration)
      {:error, :changed_my_mind}
    end)

    assert Ash.read!(PastRegistration) == []
    assert %{matches: [%{registrations: [%{removed_at: nil}]}]} = PlayerDirectory.get("1")
  end
end
