defmodule Yabet.Osrs.BackfillTest do
  # Serial: shares the global Req.Test stub and writes to the legacy `players` table.
  use Yabet.DataCase, async: false

  alias Yabet.Bingo
  alias Yabet.Osrs
  alias Yabet.Repo
  alias Yabet.WOM.Client

  import Yabet.Fixtures

  setup do
    event = event(%{max_accounts_per_participant: 1})
    team = team(event)

    %{event: event, team: team}
  end

  # The legacy table the migration read from. Still present, still the only place
  # the old usernames live.
  defp legacy_player!(username, team_id) do
    Repo.query!(
      "INSERT INTO players (username, team_id) VALUES ($1, $2)",
      [username, team_id]
    )
  end

  # Stands in for what BackfillLegacyEvent created: a participant per legacy row,
  # carrying the team and nothing else.
  defp legacy_participant!(event, team) do
    participant(event, %{discord_user_id: nil, team_id: team.id})
  end

  defp stub_wom(by_username) do
    Req.Test.stub(Client, fn conn ->
      username = conn.request_path |> String.split("/") |> List.last() |> URI.decode()

      case Map.fetch(by_username, username) do
        {:ok, details} ->
          Req.Test.json(conn, details)

        :error ->
          conn
          |> Plug.Conn.put_status(404)
          |> Req.Test.json(%{"message" => "Player not found."})
      end
    end)
  end

  test "links each legacy username to an account and registers it", %{event: event, team: team} do
    legacy_player!("Zezima", team.id)
    legacy_player!("Lynx Titan", team.id)

    one = legacy_participant!(event, team)
    two = legacy_participant!(event, team)

    stub_wom(%{
      "Zezima" =>
        wom_player_details(%{"id" => 1135, "username" => "zezima", "displayName" => "Zezima"}),
      "Lynx Titan" =>
        wom_player_details(%{
          "id" => 1057,
          "username" => "lynx titan",
          "displayName" => "Lynx Titan"
        })
    })

    assert {:ok, tally} = Osrs.Backfill.run(event_id: event.id)

    assert tally.linked == 2
    assert tally.failed == []

    # Both participants ended up with exactly one account.
    for participant <- [one, two] do
      assert Bingo.get_participant!(participant.id, load: [:account_count]).account_count == 1
    end

    assert {:ok, accounts} = Osrs.list_accounts()
    assert Enum.map(accounts, & &1.wom_player_id) |> Enum.sort() == [1057, 1135]
  end

  test "seeds a name history and a snapshot for each account", %{event: event, team: team} do
    legacy_player!("Zezima", team.id)
    legacy_participant!(event, team)

    stub_wom(%{"Zezima" => wom_player_details()})

    assert {:ok, %{linked: 1}} = Osrs.Backfill.run(event_id: event.id)

    [account] = Osrs.list_accounts!()

    # The snapshot comes free with the account lookup, so it lands immediately.
    assert {:ok, snapshot} = Osrs.current_snapshot(account.id)
    assert snapshot.overall_experience == 27_957_906
  end

  test "is idempotent: a second run links nothing new", %{event: event, team: team} do
    legacy_player!("Zezima", team.id)
    legacy_participant!(event, team)

    stub_wom(%{"Zezima" => wom_player_details()})

    assert {:ok, %{linked: 1}} = Osrs.Backfill.run(event_id: event.id)
    # Resumability matters: 46 accounts at WOM's un-keyed 20/min is minutes of
    # requests, any of which can fail and force a re-run.
    assert {:ok, %{linked: 0, skipped: 0, failed: []}} = Osrs.Backfill.run(event_id: event.id)

    assert length(Osrs.list_accounts!()) == 1
  end

  test "a resumed run retries the username that failed, not one already linked", %{
    event: event,
    team: team
  } do
    legacy_player!("Zezima", team.id)
    legacy_player!("Lynx Titan", team.id)

    legacy_participant!(event, team)
    legacy_participant!(event, team)

    zezima =
      wom_player_details(%{"id" => 1135, "username" => "zezima", "displayName" => "Zezima"})

    lynx =
      wom_player_details(%{
        "id" => 1057,
        "username" => "lynx titan",
        "displayName" => "Lynx Titan"
      })

    # First pass: WOM is down for Lynx Titan.
    stub_wom(%{"Zezima" => zezima})

    assert {:ok, %{linked: 1, failed: [{"Lynx Titan", _}]}} =
             Osrs.Backfill.run(event_id: event.id)

    # Second pass: WOM is back. It has to reach Lynx Titan rather than retrying
    # Zezima, who is already linked.
    stub_wom(%{"Zezima" => zezima, "Lynx Titan" => lynx})
    assert {:ok, %{linked: 1, skipped: 0, failed: []}} = Osrs.Backfill.run(event_id: event.id)

    assert Enum.map(Osrs.list_accounts!(), & &1.wom_player_id) |> Enum.sort() == [1057, 1135]
  end

  test "reports a username WOM cannot resolve without failing the run", %{
    event: event,
    team: team
  } do
    legacy_player!("Zezima", team.id)
    legacy_player!("Deleted Account", team.id)

    legacy_participant!(event, team)
    legacy_participant!(event, team)

    stub_wom(%{"Zezima" => wom_player_details()})

    assert {:ok, tally} = Osrs.Backfill.run(event_id: event.id)

    # The good one still landed; the bad one is reported for an admin.
    assert tally.linked == 1
    assert [{"Deleted Account", :not_on_hiscores}] = tally.failed
  end

  test "keeps players on the team they were already on", %{event: event, team: team} do
    other_team = team(event, %{team_name: "Bandos Enjoyers"})

    legacy_player!("Zezima", team.id)
    legacy_player!("Lynx Titan", other_team.id)

    first = legacy_participant!(event, team)
    second = participant(event, %{discord_user_id: nil, team_id: other_team.id})

    stub_wom(%{
      "Zezima" =>
        wom_player_details(%{"id" => 1135, "username" => "zezima", "displayName" => "Zezima"}),
      "Lynx Titan" =>
        wom_player_details(%{
          "id" => 1057,
          "username" => "lynx titan",
          "displayName" => "Lynx Titan"
        })
    })

    assert {:ok, %{linked: 2}} = Osrs.Backfill.run(event_id: event.id)

    assert account_display_name(first) == "Zezima"
    assert account_display_name(second) == "Lynx Titan"
  end

  defp account_display_name(participant) do
    participant.id
    |> Bingo.get_participant!(load: [participant_accounts: :account])
    |> Map.fetch!(:participant_accounts)
    |> hd()
    |> Map.fetch!(:account)
    |> Map.fetch!(:display_name)
  end
end
