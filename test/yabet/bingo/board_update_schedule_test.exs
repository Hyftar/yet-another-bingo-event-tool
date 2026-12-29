defmodule Yabet.Bingo.BoardUpdateScheduleTest do
  use Yabet.DataCase, async: true

  alias Yabet.Bingo
  alias Yabet.Bingo.BoardUpdateSchedule

  import Yabet.Fixtures

  @event %{
    starts_at: ~U[2026-08-01 18:00:00Z],
    ends_at: ~U[2026-08-04 20:00:00Z],
    board_updates_cron: nil,
    board_updates_timezone: nil,
    board_updates_since: nil
  }
  # 9:00 and 21:00 in Toronto, which is 13:00 and 1:00.
  @cron %{@event | board_updates_cron: "0 9,21 * * *", board_updates_timezone: "America/Toronto"}

  defp due(now, event \\ @event), do: BoardUpdateSchedule.due(event, now)
  defp day(day), do: %{day: day, key: day}
  defp final(event \\ @event), do: %{day: :final, key: event.ends_at}

  defp save(event, attrs) do
    event |> Ash.Changeset.for_update(:update_settings, attrs) |> Ash.update()
  end

  defp save!(event, attrs) do
    {:ok, event} = save(event, attrs)
    event
  end

  describe "without a cron expression" do
    test "comes due every 24 hours from the start, for an hour" do
      assert due(~U[2026-08-01 17:00:00Z]) == nil
      assert due(~U[2026-08-01 18:00:00Z]) == nil
      assert due(~U[2026-08-02 17:59:59Z]) == nil
      assert due(~U[2026-08-02 18:00:00Z]) == day(1)
      assert due(~U[2026-08-02 18:59:59Z]) == day(1)
      assert due(~U[2026-08-02 19:00:00Z]) == nil
      assert due(~U[2026-08-04 18:04:00Z]) == day(3)
    end

    test "goes on without an end date, but not without a start" do
      assert due(~U[2026-09-01 18:00:00Z], %{@event | ends_at: nil}) == day(31)
      assert due(~U[2026-09-01 18:00:00Z], %{@event | starts_at: nil}) == nil
    end
  end

  describe "with a cron expression" do
    test "comes due when it says, with the day of the event it is" do
      evening = ~U[2026-08-02 01:00:00Z]
      morning = ~U[2026-08-02 13:00:00Z]

      assert due(~U[2026-08-01 18:00:00Z], @cron) == nil
      assert due(~U[2026-08-02 00:59:59Z], @cron) == nil
      assert due(evening, @cron) == %{day: 1, key: evening}
      assert due(~U[2026-08-02 01:59:59Z], @cron) == %{day: 1, key: evening}
      assert due(~U[2026-08-02 02:00:00Z], @cron) == nil
      assert due(morning, @cron) == %{day: 1, key: morning}
      assert due(~U[2026-08-02 18:30:00Z], @cron) == nil
      assert %{day: 2} = due(~U[2026-08-03 01:00:00Z], @cron)
    end

    test "has nothing from before the start" do
      event = %{@cron | starts_at: ~U[2026-08-02 13:10:00Z]}
      assert due(~U[2026-08-02 13:20:00Z], event) == nil
      assert due(~U[2026-08-02 13:00:00Z], %{event | starts_at: ~U[2026-08-02 13:00:00Z]}) == nil
    end
  end

  test "comes due once more when the last gains are in, and never after" do
    for event <- [@event, @cron] do
      assert due(~U[2026-08-04 20:00:00Z], event) == nil
      assert due(~U[2026-08-04 20:59:59Z], event) == nil
      assert due(~U[2026-08-04 21:00:00Z], event) == final()
      assert due(~U[2026-08-04 21:59:59Z], event) == final()
      assert due(~U[2026-08-04 22:00:00Z], event) == nil
      assert due(~U[2026-08-05 13:03:00Z], event) == nil
    end
  end

  test "a last day that ends on the hour gets one update, the final one" do
    event = %{@event | ends_at: ~U[2026-08-03 18:00:00Z]}
    assert due(~U[2026-08-03 18:01:00Z], event) == nil
    assert due(~U[2026-08-03 19:01:00Z], event) == final(event)
  end

  test "does not look for what was due before the schedule was set" do
    since = ~U[2026-08-02 13:20:00Z]
    assert due(~U[2026-08-02 13:21:00Z], %{@cron | board_updates_since: since}) == nil
    assert %{day: 2} = due(~U[2026-08-03 01:00:00Z], %{@cron | board_updates_since: since})

    assert due(~U[2026-08-02 18:30:00Z], %{@event | board_updates_since: ~U[2026-08-02 18:20:00Z]}) ==
             nil
  end

  test "only a change to the schedule itself counts as setting it" do
    event = event(%{board_updates: true})
    assert event.board_updates_since == nil

    event = save!(event, %{name: "Renamed", board_updates: true})
    assert event.board_updates_since == nil

    event =
      save!(event, %{
        board_updates_cron: "0 9 * * *",
        board_updates_timezone: "America/Toronto"
      })

    assert DateTime.diff(DateTime.utc_now(), event.board_updates_since) < 60
    assert Bingo.get_event!(event.id).board_updates_since == event.board_updates_since
  end

  test "refuses a schedule it could not follow" do
    event = event()

    for {attrs, message} <- [
          {%{board_updates_cron: "daily"}, "must be a cron expression"},
          {%{board_updates_cron: "* 9 * * *"}, "more than once an hour"},
          {%{board_updates_cron: "0 9 * * *"}, "is required"},
          {%{board_updates_timezone: "Middle/Earth"}, "not a known timezone"}
        ] do
      assert {:error, error} = save(event, attrs)
      assert Exception.message(error) =~ message
    end
  end

  test "lists the next ones, from the start and up to the end" do
    upcoming = &BoardUpdateSchedule.upcoming(&1, &2, 3)
    before = ~U[2026-07-01 00:00:00Z]

    assert upcoming.(@event, before) ==
             [~U[2026-08-02 18:00:00Z], ~U[2026-08-03 18:00:00Z], ~U[2026-08-04 18:00:00Z]]

    assert upcoming.(@event, ~U[2026-08-03 18:00:00Z]) == [~U[2026-08-04 18:00:00Z]]

    assert upcoming.(@cron, before) ==
             [~U[2026-08-02 01:00:00Z], ~U[2026-08-02 13:00:00Z], ~U[2026-08-03 01:00:00Z]]

    assert upcoming.(@cron, ~U[2026-08-04 13:00:00Z]) == []
    assert upcoming.(%{@cron | starts_at: nil}, before) == []
  end
end
