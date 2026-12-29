defmodule Yabet.Bingo.EventTest do
  use Yabet.DataCase, async: true
  use Oban.Testing, repo: Yabet.Repo

  import Yabet.Fixtures

  alias Yabet.Bingo
  alias Yabet.Discord.EventLookup
  alias Yabet.Workers.SyncMetricGainsDispatchWorker
  alias Yabet.Workers.UpdateCompetitionWorker

  @loads [:phase, :ended?, :in_play?, :registration_open?]

  defp from_now(amount, unit), do: DateTime.add(DateTime.utc_now(), amount, unit)

  defp over(attrs \\ %{}) do
    event(Map.merge(%{starts_at: from_now(-9, :day), ends_at: from_now(-1, :minute)}, attrs))
  end

  test "an event past its end date is finished whatever its status says" do
    for status <- [:draft, :open, :running, :finished] do
      event = Ash.load!(over(%{status: status}), @loads)

      assert event.status == status
      assert event.phase == :finished
      assert event.ended?
      refute event.in_play?
      refute event.registration_open?
    end
  end

  test "an event with time left, or no end date, follows its status until it starts" do
    for ends_at <- [from_now(2, :day), nil], status <- [:draft, :open, :running] do
      attrs = %{status: status, starts_at: from_now(1, :day), ends_at: ends_at}
      event = Ash.load!(event(attrs), @loads)

      assert event.phase == status
      refute event.ended?
    end
  end

  test "an event finished early is finished" do
    assert Ash.load!(event(%{status: :finished}), @loads).phase == :finished
  end

  test "moving the end date into the future brings it back" do
    event = Bingo.update_event!(over(), %{ends_at: from_now(1, :day)}, load: @loads)
    assert event.phase == :running
  end

  test "the bot no longer finds it, nor trips over it next to a live one" do
    guild = "900000000000000001"
    over(%{discord_guild_id: guild})

    assert EventLookup.for_guild(guild) == {:error, :no_event}
    assert EventLookup.in_play_for_guild(guild, []) == {:error, :no_event}

    live = event(%{discord_guild_id: guild, ends_at: nil})
    assert {:ok, %{id: id}} = EventLookup.for_guild(guild)
    assert id == live.id
  end

  test "of two live events, only the one still taking registrations is meant" do
    guild = "900000000000000002"
    event(%{discord_guild_id: guild, status: :running})
    event(%{discord_guild_id: guild, status: :open, registration_closes_at: from_now(-1, :day)})

    open =
      event(%{discord_guild_id: guild, status: :open, registration_closes_at: from_now(1, :day)})

    assert {:ok, %{id: id}} = EventLookup.for_guild(guild)
    assert id == open.id
  end

  test "gains are read for a day after the end, and no longer" do
    just_over = over()
    long_over = over(%{ends_at: from_now(-2, :day)})
    stopped = over(%{status: :finished})
    live = event()

    ids = Enum.map(Bingo.list_events_needing_gains!(), & &1.id)

    assert just_over.id in ids
    assert live.id in ids
    refute long_over.id in ids
    refute stopped.id in ids
  end

  test "an event past its start is being played, even if nobody marked it as started" do
    unmarked = event(%{status: :open})
    upcoming = event(%{status: :open, starts_at: from_now(1, :day)})
    ids = Enum.map(Bingo.list_running_events!(), & &1.id)

    assert unmarked.id in ids
    refute upcoming.id in ids
    refute over().id in ids
  end

  test "registration cannot be opened once it is over" do
    assert {:error, _} = Bingo.open_registration(over(%{status: :draft}))
  end

  test "a new event is a draft and has to say when it takes place" do
    assert {:error, _} = Bingo.plan_event(%{name: "Undated"})
    assert {:error, _} = Bingo.plan_event(%{name: "Sneaky", status: :running})

    dates = %{starts_at: from_now(1, :day), ends_at: from_now(2, :day)}
    assert {:ok, %{status: :draft}} = Bingo.plan_event(Map.put(dates, :name, "Planned"))
  end

  test "an open event is running from its start date, and a draft is not" do
    assert %{phase: :running, in_play?: true, registration_open?: true} =
             Ash.load!(event(%{status: :open}), @loads)

    assert %{phase: :draft, in_play?: false} = Ash.load!(event(%{status: :draft}), @loads)
    assert Ash.load!(event(%{status: :open, starts_at: nil}), @loads).phase == :open
  end

  describe "finishing" do
    test "ends the event for the bot too, and reads the gains one last time" do
      guild = "900000000000000003"
      event = event(%{status: :open, discord_guild_id: guild})

      assert {:ok, finished} = Bingo.finish_event(event, load: @loads)
      assert %{status: :finished, phase: :finished, in_play?: false} = finished
      assert EventLookup.in_play_for_guild(guild, []) == {:error, :no_event}
      assert_enqueued(worker: UpdateCompetitionWorker, args: %{event_id: event.id})

      assert_enqueued(
        worker: SyncMetricGainsDispatchWorker,
        args: %{event_id: event.id},
        scheduled_at: {from_now(600, :second), delta: 60}
      )
    end

    test "is refused for anything not running, going by the database" do
      stale = event(%{status: :open})
      Bingo.update_event!(stale, %{starts_at: from_now(1, :day)})

      for event <- [stale, event(%{status: :draft}), over(), over(%{status: :finished})] do
        assert {:error, _} = Bingo.finish_event(event)
        assert Bingo.get_event!(event.id).status == event.status
      end

      assert all_enqueued(worker: SyncMetricGainsDispatchWorker) == []
    end
  end

  test "a finished event is not reopened by a page that still shows a draft" do
    draft = event(%{status: :draft})
    draft |> Bingo.open_registration!() |> Bingo.finish_event!()

    assert {:error, _} = Bingo.open_registration(draft)
    assert Bingo.get_event!(draft.id).status == :finished
  end

  test "amounts the database cannot hold are refused" do
    for field <- [:prize_pool, :max_accounts_per_participant] do
      assert {:error, %Ash.Error.Invalid{}} =
               Bingo.update_event(event(), %{field => 99_999_999_999_999_999_999})
    end
  end

  test "Discord ids have to look like ones" do
    good = ["12345678901234567", "18446744073709551615", nil]

    bad = [
      "1234567890123456",
      "18446744073709551616",
      "<#700000000000000000>",
      "70000000000000000a",
      "general"
    ]

    for field <- [:discord_guild_id, :discord_channel_id] do
      for id <- good, do: assert(%{} = event(%{field => id}))
      for id <- bad, do: assert({:error, _} = Bingo.update_event(event(), %{field => id}))
    end
  end

  test "WOM competition ids have to be possible" do
    for id <- [0, -1, 2_147_483_648],
        do: assert({:error, _} = Bingo.update_event(event(), %{wom_competition_id: id}))
  end
end
