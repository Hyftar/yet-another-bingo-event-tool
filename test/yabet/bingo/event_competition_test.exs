defmodule Yabet.Bingo.EventCompetitionTest do
  # The WOM stub is global, so these run serially.
  use Yabet.DataCase, async: false
  use Oban.Testing, repo: Yabet.Repo

  import ExUnit.CaptureLog
  import Yabet.Fixtures

  alias Yabet.Bingo
  alias Yabet.Bingo.CompetitionCode
  alias Yabet.Bingo.EventCompetition
  alias Yabet.WomCompetitionStub, as: Wom
  alias Yabet.Workers.CreateCompetitionWorker
  alias Yabet.Workers.SyncAccountWorker
  alias Yabet.Workers.SyncCompetitionsDispatchWorker
  alias Yabet.Workers.SyncCompetitionWorker

  @group 139
  @group_code "999-888-777"
  @id Wom.id()

  defp upcoming(attrs \\ %{}) do
    now = DateTime.utc_now()
    dates = %{starts_at: DateTime.add(now, 1, :day), ends_at: DateTime.add(now, 8, :day)}
    event(Map.merge(Map.put(dates, :status, :open), attrs))
  end

  defp in_clan, do: %{wom_group_id: @group, wom_group_verification_code: @group_code}

  defp player(event, team, name) do
    participant = participant(event, %{team_id: team && team.id})
    account = account(%{username: name, display_name: name})
    {:ok, _registration} = Bingo.register_account(participant.id, account.id)
    %{participant: participant, account: account}
  end

  defp known(players), do: for(player <- players, do: known_as(player.account))
  defp known_as(account), do: {account.username, account.wom_player_id}

  # What is logged must never have a code in it.
  defp run(worker, event, opts \\ []) do
    {result, log} = with_log(fn -> perform_job(worker, %{event_id: event.id}, opts) end)

    for code <- [@group_code, Wom.code()] do
      refute log =~ code
      refute inspect(result) =~ code
    end

    result
  end

  defp create(event, opts \\ []), do: run(CreateCompetitionWorker, event, opts)
  defp sync(event), do: run(SyncCompetitionWorker, event)
  defp again(event), do: Bingo.get_event!(event.id)
  defp problem(event), do: again(event).wom_competition_problem
  defp code(event), do: event |> again() |> CompetitionCode.fetch()

  defp teams(wom) do
    wom
    |> Wom.competition()
    |> Map.fetch!("participations")
    |> Enum.group_by(& &1["teamName"], & &1["player"]["username"])
  end

  # Nothing but reads since the last time this was asked.
  defp untouched? do
    receive do
      {:wom, "GET", _path, _body} -> untouched?()
      {:wom, _method, _path, _body} -> false
    after
      0 -> true
    end
  end

  describe "creating one" do
    test "puts the teams in it, and saves its ID and code" do
      event = upcoming(%{name: "Summer Bingo"})
      grapes = team(event, %{team_name: "Grapes"})
      team(event, %{team_name: "Nobody"})
      one = player(event, grapes, "one")
      player(event, nil, "loose")
      wom = Wom.setup(players: known([one]))

      assert :ok = create(event)

      assert %{"title" => "Summer Bingo", "groupId" => nil} = Wom.competition(wom)
      assert teams(wom) == %{"Grapes" => ["one"]}
      assert %{wom_competition_id: @id, wom_created_competition_id: @id} = again(event)
      assert code(event) == {:ok, Wom.code()}

      # Everything was right from the start.
      untouched?()
      assert :ok = sync(event)
      assert untouched?()
    end

    test "under a clan uses the clan's code, then and from then on" do
      event = upcoming(in_clan())
      player(event, team(event), "one")
      wom = Wom.setup(groups: [{@group, @group_code}])

      assert :ok = create(event)
      assert %{"groupId" => @group} = Wom.competition(wom)
      assert code(event) == {:ok, @group_code}

      Bingo.update_event!(event, %{name: "Renamed"})
      assert :ok = sync(event)
      assert %{"title" => "Renamed"} = Wom.competition(wom)
    end

    test "for an event being played starts back when the event did" do
      event = event()
      player(event, team(event), "one")
      wom = Wom.setup()

      assert :ok = create(event)
      assert_enqueued(worker: SyncCompetitionWorker, args: %{event_id: event.id})
      assert :ok = sync(event)

      expected = event.starts_at |> DateTime.truncate(:millisecond) |> DateTime.to_iso8601()
      assert Wom.competition(wom)["startsAt"] == expected
    end

    test "is refused before asking WOM when something is missing" do
      Wom.setup()
      assert {:error, :no_players} = EventCompetition.enqueue(upcoming())

      no_code = upcoming(%{wom_group_id: @group})
      player(no_code, team(no_code), "one")
      assert {:error, :no_group_code} = EventCompetition.enqueue(no_code)

      assert {:error, :over} = EventCompetition.enqueue(event(%{status: :finished}))
      assert {:error, :missing_dates} = EventCompetition.enqueue(event(%{ends_at: nil}))

      assert {:error, :has_competition} =
               EventCompetition.enqueue(event(%{wom_competition_id: 5}))

      refute_received {:wom, _method, _path, _body}
      assert all_enqueued() == []
    end

    test "says what WOM would not have" do
      event = upcoming(in_clan())
      player(event, team(event), "one")

      Wom.setup(groups: [{@group, "another"}])
      assert {:cancel, _reason} = create(event)
      assert problem(event) == %{"kind" => "wrong_code"}
      stop_supervised!(Agent)

      Wom.setup()
      assert {:cancel, _reason} = create(event)
      assert problem(event) == %{"kind" => "no_group"}
      stop_supervised!(Agent)

      wom = Wom.setup(groups: [{@group, @group_code}])
      refusal = %{"code" => "OPTED_OUT_PARTICIPANTS_FOUND", "data" => ["One"]}
      Wom.fail(wom, "POST", {403, refusal})
      assert {:cancel, _reason} = create(event)
      assert problem(event) == %{"kind" => "opted_out", "names" => ["One"]}

      Wom.work(wom)
      assert :ok = create(event)
      assert problem(event) == nil
    end

    test "finds the one under a clan that an attempt without an answer made" do
      event = upcoming(in_clan())
      player(event, team(event), "one")
      wom = Wom.setup(groups: [{@group, @group_code}])

      Wom.fail(wom, "POST", :lost)
      assert {:error, _reason} = create(event)
      assert again(event).wom_competition_id == nil

      Wom.fail(wom, "POST", {500, %{}})
      assert :ok = create(event, attempt: 2)
      assert again(event).wom_competition_id == @id
      assert code(event) == {:ok, @group_code}
    end

    test "finds that one also when it is asked for all over again" do
      event = upcoming(in_clan())
      player(event, team(event), "one")
      wom = Wom.setup(groups: [{@group, @group_code}])
      Wom.fail(wom, "POST", :lost)
      assert {:error, _reason} = create(event)

      Wom.fail(wom, "POST", {500, %{}})
      assert :ok = create(event)
    end

    test "does not take the one of another event with the same name and end" do
      event = upcoming(in_clan())
      player(event, team(event), "one")
      Wom.setup(groups: [{@group, @group_code}])
      assert :ok = create(event)

      twin = upcoming(Map.merge(in_clan(), %{ends_at: event.ends_at}))
      player(twin, team(twin), "two")
      untouched?()
      assert :ok = create(twin)
      refute untouched?()
    end

    test "is not repeated without a clan after being cut off, until it is asked for again" do
      event = upcoming()
      player(event, team(event), "one")
      Wom.setup()

      # What is left when the process dies before there is an answer.
      Bingo.note_competition_problem!(event, %{"kind" => "maybe_created"})
      assert {:cancel, :maybe_created} = create(event, attempt: 2)
      assert untouched?()
      assert :ok = create(event)
    end

    test "never enters the whole clan for want of players" do
      event = upcoming(in_clan())
      participant = participant(event, %{team_id: team(event).id})
      {:ok, _} = Bingo.register_account(participant.id, account(%{wom_status: :archived}).id)
      Wom.setup(groups: [{@group, @group_code}])

      assert {:cancel, :no_players} = create(event)
      assert untouched?()
    end

    test "is not tried again without a clan, when WOM may have done it" do
      event = upcoming()
      player(event, team(event), "one")
      wom = Wom.setup()

      Wom.fail(wom, "POST", :lost)
      assert {:cancel, :maybe_created} = create(event)
      assert problem(event) == %{"kind" => "maybe_created"}
    end

    test "waits when WOM is rate limiting" do
      event = upcoming()
      player(event, team(event), "one")
      Wom.fail(Wom.setup(), "POST", {429, %{"message" => "Too many"}})

      assert {:snooze, _seconds} = create(event)
      assert problem(event) == nil
    end

    test "goes back to an earlier one that the event stopped using" do
      event = upcoming()
      player(event, team(event), "one")
      wom = Wom.setup()
      assert :ok = create(event)

      Bingo.update_event!(again(event), %{wom_competition_id: nil})
      untouched?()
      assert :ok = create(event)
      assert again(event).wom_competition_id == @id
      assert untouched?()

      # With its own code, not that of what was used in the meantime.
      settings =
        &(event |> again() |> Ash.Changeset.for_update(:update_settings, &1) |> Ash.update!())

      settings.(%{wom_competition_id: 77, wom_verification_code: "another"})
      settings.(%{wom_competition_id: nil, name: "Renamed"})
      assert :ok = create(event)
      assert code(event) == {:ok, Wom.code()}
      assert :ok = sync(event)

      # Nor is it lost when it is removed from the settings.
      settings.(%{remove_wom_verification_code: true, name: "Once more"})
      assert :ok = sync(event)
      assert Wom.competition(wom)["title"] == "Once more"

      # Gone from WOM, so this time there has to be a new one.
      Bingo.update_event!(again(event), %{wom_competition_id: nil})
      Wom.forget(wom)
      assert :ok = create(event)
      assert Wom.competition(wom)
    end
  end

  describe "keeping it up to date" do
    setup do
      event = upcoming()
      grapes = team(event, %{team_name: "Grapes"})
      one = player(event, grapes, "one")
      wom = Wom.setup(players: known([one]))
      :ok = create(event)
      Oban.drain_queue(queue: :default, with_scheduled: true)
      untouched?()
      %{event: event, grapes: grapes, one: one, wom: wom}
    end

    test "follows the teams and who is on them", context do
      %{event: event, grapes: grapes, one: one, wom: wom} = context
      melons = team(event, %{team_name: "Melons"})
      two = player(event, melons, "two")
      assert :ok = sync(event)
      assert teams(wom) == %{"Grapes" => ["one"], "Melons" => ["two"]}

      Bingo.assign_team!(one.participant, melons.id)
      Bingo.rename_team!(melons, "Water Melons")
      Bingo.withdraw_participant!(two.participant)
      assert :ok = sync(event)
      assert teams(wom) == %{"Water Melons" => ["one"]}

      Bingo.assign_team!(Ash.reload!(one.participant), grapes.id)
      assert :ok = sync(event)
      assert teams(wom) == %{"Grapes" => ["one"]}
    end

    test "queues one sync for any number of changes, and none that do not matter", context do
      %{event: event, grapes: grapes, one: one} = context
      Repo.delete_all(Oban.Job)

      Bingo.configure_team!(grapes, %{board_updates: false})
      Bingo.note_competition_problem!(again(event), %{"kind" => "gone"})
      assert all_enqueued(worker: SyncCompetitionWorker) == []

      Bingo.rename_team!(grapes, "Raisins")
      Bingo.assign_team!(one.participant, nil)
      player(event, grapes, "two")
      assert [_only] = all_enqueued(worker: SyncCompetitionWorker)
    end

    test "leaves a competition that was typed in alone", %{event: event} do
      Bingo.update_event!(again(event), %{wom_competition_id: 77})
      Repo.delete_all(Oban.Job)

      player(event, team(event), "two")
      assert all_enqueued(worker: SyncCompetitionWorker) == []
      assert {:cancel, :not_ours} = sync(event)
      assert {:error, :not_ours} = EventCompetition.delete(event)
      assert untouched?()
    end

    test "does not show what is on the board before the event starts", context do
      %{event: event, wom: wom} = context
      [tile | _rest] = board(event).tiles
      Bingo.add_metric_goal!(%{parent_id: root(tile).id, metric: "zulrah", target: 5})

      assert :ok = sync(event)
      assert [%{"metric" => "overall"}] = Wom.competition(wom)["metrics"]

      now = DateTime.utc_now()
      Bingo.update_event!(again(event), %{starts_at: DateTime.add(now, -1, :minute)})
      assert :ok = sync(event)
      assert [%{"metric" => "zulrah"}] = Wom.competition(wom)["metrics"]
    end

    test "keeps a player WOM knows was renamed, whatever name we have", context do
      %{event: event, one: one, wom: wom} = context
      Wom.rename(wom, one.account.wom_player_id, "won")
      player(event, team(event, %{team_name: "Melons"}), "two")

      assert :ok = sync(event)
      assert teams(wom) == %{"Grapes" => ["won"], "Melons" => ["two"]}
    end

    test "two accounts by the same name do not hold up everybody else", context do
      %{event: event, wom: wom} = context
      stale = player(event, team(event, %{team_name: "Melons"}), "One")
      player(event, team(event, %{team_name: "Plums"}), "two")

      assert {:cancel, {:unrecognised, ["One"]}} = sync(event)
      assert teams(wom) == %{"Grapes" => ["one"], "Plums" => ["two"]}
      # Whose name that is now is for WOM to say.
      assert_enqueued(worker: SyncAccountWorker, args: %{osrs_account_id: stale.account.id})
    end

    test "a player whose profile was merged into another keeps their place, and is named",
         context do
      %{event: event, one: one, wom: wom} = context
      Wom.merge(wom, one.account.wom_player_id, 5)
      untouched?()

      # Still under the name we know, so there is nothing to change.
      assert {:cancel, {:unrecognised, ["one"]}} = sync(event)
      assert untouched?()
      assert problem(event) == %{"kind" => "unrecognised", "names" => ["one"]}

      # Our profile turns out to be archived, by a name that is nobody's.
      account(%{
        wom_player_id: one.account.wom_player_id,
        username: "archive1",
        display_name: "archive1",
        wom_status: :archived
      })

      player(event, team(event, %{team_name: "Melons"}), "two")
      assert {:cancel, {:unrecognised, ["archive1"]}} = sync(event)
      assert teams(wom) == %{"Melons" => ["two"]}
    end

    test "an end moved to the past is passed on, and nothing else after that", context do
      %{event: event, wom: wom} = context
      now = DateTime.utc_now()
      dates = %{starts_at: DateTime.add(now, -2, :hour), ends_at: DateTime.add(now, -1, :hour)}
      Bingo.update_event!(again(event), Map.put(dates, :name, "Renamed"))

      assert :ok = sync(event)
      assert {:ok, ends_at, 0} = DateTime.from_iso8601(Wom.competition(wom)["endsAt"])
      assert DateTime.diff(ends_at, dates.ends_at) == 0
      refute Wom.competition(wom)["title"] == "Renamed"
    end

    test "gives teams names that WOM takes, and that differ", %{event: event, wom: wom} do
      long = String.duplicate("Grape", 10)

      for {name, player} <- [{long, "a"}, {long <> "s", "b"}, {"grapes", "c"}] do
        player(event, team(event, %{team_name: name}), player)
      end

      Bingo.update_event!(again(event), %{name: String.duplicate("Bingo ", 20)})
      assert :ok = sync(event)
      cut = String.duplicate("Grape", 6)

      assert teams(wom) == %{
               "Grapes" => ["one"],
               cut => ["a"],
               (String.slice(cut, 0, 26) <> " (2)") => ["b"],
               "grapes (2)" => ["c"]
             }
    end

    test "says so when it is gone or the code is wrong, until that is solved", context do
      %{event: event, wom: wom} = context
      Bingo.update_event!(again(event), %{name: "Renamed", wom_verification_code: "wrong"})
      assert {:cancel, _reason} = sync(event)
      assert problem(event) == %{"kind" => "wrong_code"}

      Bingo.update_event!(again(event), %{wom_verification_code: Wom.code()})
      assert :ok = sync(event)
      assert problem(event) == nil

      Wom.forget(wom)
      assert {:cancel, _reason} = sync(event)
      assert problem(event) == %{"kind" => "gone"}
    end

    test "only an event that is not over is kept up to date", %{event: event} do
      event()
      Repo.delete_all(Oban.Job)
      assert :ok = perform_job(SyncCompetitionsDispatchWorker, %{})
      assert [%{args: %{"event_id" => id}}] = all_enqueued(worker: SyncCompetitionWorker)
      assert id == event.id

      Bingo.update_event!(again(event), %{status: :finished})
      Repo.delete_all(Oban.Job)
      assert :ok = perform_job(SyncCompetitionsDispatchWorker, %{})
      assert all_enqueued() == []
      assert {:cancel, :over} = sync(event)
    end
  end

  describe "deleting it" do
    setup do
      event = upcoming()
      player(event, team(event), "one")
      wom = Wom.setup()
      :ok = create(event)
      %{event: event, wom: wom}
    end

    test "takes it off WOM and the event, and can be followed by another", context do
      %{event: event, wom: wom} = context
      assert {:ok, _event} = EventCompetition.delete(event)
      assert Wom.competition(wom) == nil
      assert %{wom_competition_id: nil, wom_created_competition_id: nil} = again(event)
      assert code(event) == {:error, :no_code}

      assert :ok = create(event)
      assert Wom.competition(wom)
    end

    test "works for one that is gone already", %{event: event, wom: wom} do
      Wom.forget(wom)
      assert {:ok, %{wom_competition_id: nil}} = EventCompetition.delete(event)
    end

    test "leaves the event as it is when WOM refuses", %{event: event, wom: wom} do
      Wom.fail(wom, "DELETE", {500, %{}})
      assert {:error, _reason} = EventCompetition.delete(event)
      assert again(event).wom_competition_id == @id
    end

    test "is refused once the event is over", %{event: event, wom: wom} do
      Bingo.update_event!(again(event), %{status: :finished})
      assert {:error, :over} = EventCompetition.delete(event)
      assert Wom.competition(wom)
    end
  end

  test "a new code for the clan is used for its competition too" do
    event = upcoming(in_clan())
    player(event, team(event), "one")
    Wom.setup(groups: [{@group, @group_code}])
    :ok = create(event)

    # From before the competition was there, as an open page would have it.
    save = fn attrs ->
      event |> Ash.Changeset.for_update(:update_settings, attrs) |> Ash.update!()
    end

    save.(%{wom_group_verification_code: "123-123-123"})
    assert code(event) == {:ok, "123-123-123"}
    assert CompetitionCode.fetch_group(again(event)) == {:ok, "123-123-123"}

    save.(%{wom_group_verification_code: "1", wom_verification_code: "2"})
    assert code(event) == {:ok, "2"}

    # The code of another clan is of no use to it.
    save.(%{wom_group_id: 7, wom_group_verification_code: "3"})
    assert code(event) == {:ok, "2"}
  end
end
