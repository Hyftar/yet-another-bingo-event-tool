defmodule Yabet.Bingo.MergeParticipantsTest do
  use Yabet.DataCase, async: true

  alias Yabet.Bingo

  import Yabet.Fixtures

  setup do
    # Single-account event, like the legacy backfill produces: one participant per
    # OSRS account, so one human is several participants.
    event = event(%{max_accounts_per_participant: 1})
    team = team(event)

    %{event: event, team: team}
  end

  defp with_account(event, attrs \\ %{}) do
    participant = participant(event, attrs)
    account = account()
    {:ok, _} = Bingo.register_account(participant.id, account.id)
    {participant, account}
  end

  test "folds several participants into one, keeping every account", %{event: event, team: team} do
    {target, main} = with_account(event, %{team_id: team.id})
    {alt_one, alt_one_account} = with_account(event, %{team_id: team.id})
    {alt_two, alt_two_account} = with_account(event, %{team_id: team.id})

    assert {:ok, merged} = Bingo.merge_participants(target.id, [alt_one.id, alt_two.id])

    assert merged.id == target.id
    assert merged.account_count == 3

    held = Enum.map(merged.participant_accounts, & &1.osrs_account_id) |> Enum.sort()
    assert held == Enum.sort([main.id, alt_one_account.id, alt_two_account.id])

    # The sources are gone.
    assert {:error, _} = Bingo.get_participant(alt_one.id)
    assert {:error, _} = Bingo.get_participant(alt_two.id)
  end

  test "deliberately exceeds the event's account cap", %{event: event, team: team} do
    # The cap stops a player registering more accounts than allowed. It has
    # nothing to say about an admin correcting the record, so the merged
    # participant ends up over it and the count is returned to say so.
    assert event.max_accounts_per_participant == 1

    {target, _} = with_account(event, %{team_id: team.id})
    {source, _} = with_account(event, %{team_id: team.id})

    assert {:ok, merged} = Bingo.merge_participants(target.id, [source.id])
    assert merged.account_count > event.max_accounts_per_participant
  end

  test "a source with no accounts just disappears", %{event: event, team: team} do
    {target, held} = with_account(event, %{team_id: team.id})
    empty = participant(event, %{team_id: team.id})

    assert {:ok, merged} = Bingo.merge_participants(target.id, [empty.id])

    assert merged.account_count == 1
    assert [%{osrs_account_id: account_id}] = merged.participant_accounts
    assert account_id == held.id
    assert {:error, _} = Bingo.get_participant(empty.id)
  end

  describe "teams" do
    test "a target with no team adopts the one its sources agree on", %{
      event: event,
      team: team
    } do
      {target, _} = with_account(event)
      {source, _} = with_account(event, %{team_id: team.id})

      assert {:ok, merged} = Bingo.merge_participants(target.id, [source.id])
      assert merged.team_id == team.id
    end

    test "refuses to guess when the participants disagree", %{event: event, team: team} do
      other_team = team(event, %{team_name: "Bandos Enjoyers"})

      {target, _} = with_account(event, %{team_id: team.id})
      {source, _} = with_account(event, %{team_id: other_team.id})

      # Picking one silently would move someone's points to another team.
      assert {:error, {:ambiguous_team, teams}} =
               Bingo.merge_participants(target.id, [source.id])

      assert Enum.sort(teams) == Enum.sort([team.id, other_team.id])
    end

    test "an explicit team_id settles the disagreement", %{event: event, team: team} do
      other_team = team(event, %{team_name: "Bandos Enjoyers"})

      {target, _} = with_account(event, %{team_id: team.id})
      {source, _} = with_account(event, %{team_id: other_team.id})

      assert {:ok, merged} =
               Bingo.merge_participants(target.id, [source.id], team_id: other_team.id)

      assert merged.team_id == other_team.id
    end
  end

  describe "what it refuses" do
    test "a target that does not exist" do
      assert {:error, :target_not_found} =
               Bingo.merge_participants(Ash.UUID.generate(), [])
    end

    test "a source that does not exist", %{event: event} do
      {target, _} = with_account(event)
      missing = Ash.UUID.generate()

      assert {:error, {:not_found, [^missing]}} =
               Bingo.merge_participants(target.id, [missing])
    end

    test "merging across events", %{event: event} do
      {target, _} = with_account(event)
      {source, _} = with_account(event())

      assert {:error, {:different_events, [source_id]}} =
               Bingo.merge_participants(target.id, [source.id])

      assert source_id == source.id
    end
  end

  test "the target listed as its own source is ignored, not an error", %{event: event} do
    {target, _} = with_account(event)

    assert {:ok, merged} = Bingo.merge_participants(target.id, [target.id, target.id])
    assert merged.account_count == 1
  end
end
