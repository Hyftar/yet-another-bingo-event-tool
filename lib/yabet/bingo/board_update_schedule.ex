defmodule Yabet.Bingo.BoardUpdateSchedule do
  @moduledoc """
  When an event's board updates are due.

  Whenever its cron expression says, on the clock of the timezone that goes with it.
  An event without one is posted every 24 hours from its start, a time of day it
  already runs on.

  Either way there is one more an hour after it ends. That one waits because it
  announces the result: what was gained in the final minutes only gets here once WOM
  has refreshed the players and `Yabet.Workers.SyncMetricGainsDispatchWorker` has run,
  up to 50 minutes later.
  """

  alias Yabet.Bingo.Event
  alias Yabet.Cron

  @day 86_400
  @settling 3_600
  # How late one may still go out, should the app have been down when it was due.
  @grace 3_600

  @typedoc """
  `day` is which day of the event it is, or `:final`, for the message. `key` is what makes
  it the same update as another, and has to survive the start being corrected by a few
  minutes: the time a cron expression gave, or the end that a final one is for. Without
  an expression the time follows the start, so there it is the day.
  """
  @type update :: %{day: pos_integer() | :final, key: DateTime.t() | pos_integer()}

  @doc "The update due at `now`, or `nil`. The answer stays the same for an hour."
  @spec due(Event.t(), DateTime.t()) :: update() | nil
  def due(%{starts_at: nil}, _now), do: nil

  def due(event, now) do
    if event.ends_at && not DateTime.after?(event.ends_at, now) do
      if wanted?(event, DateTime.add(event.ends_at, @settling), now) do
        %{day: :final, key: event.ends_at}
      end
    else
      last = last(event, now)

      if last && DateTime.after?(last, event.starts_at) && wanted?(event, last, now) do
        day = day(event, last)
        %{day: day, key: if(event.board_updates_cron, do: last, else: day)}
      end
    end
  end

  @doc """
  The event as `due/2` and `upcoming/3` should see it for one of its teams.

  A team without a cron expression of its own follows the event.
  """
  @spec for_team(map(), map()) :: map()
  def for_team(event, %{board_updates_cron: nil} = team) do
    since =
      [event.board_updates_since, team.board_updates_since]
      |> Enum.reject(&is_nil/1)
      |> Enum.max(DateTime, fn -> nil end)

    %{event | board_updates_since: since}
  end

  def for_team(event, team) do
    %{
      event
      | board_updates_cron: team.board_updates_cron,
        board_updates_timezone: team.board_updates_timezone,
        board_updates_since: team.board_updates_since
    }
  end

  @doc """
  The next few updates, for showing what a schedule comes down to.

  Leaves out the last one, which does not follow the schedule.
  """
  @spec upcoming(map(), DateTime.t(), pos_integer()) :: [DateTime.t()]
  def upcoming(%{starts_at: nil}, _now, _count), do: []

  def upcoming(event, now, count) do
    event
    |> all_after(Enum.max([event.starts_at, now], DateTime))
    |> Stream.take_while(&(is_nil(event.ends_at) or DateTime.before?(&1, event.ends_at)))
    |> Enum.take(count)
  end

  # Recent enough, and not from before the schedule was set to what it is now.
  # Otherwise choosing 20:00 at 20:30 would post right away instead of tomorrow.
  defp wanted?(%{board_updates_since: since}, at, now) do
    DateTime.diff(now, at) in 0..(@grace - 1) and
      (is_nil(since) or not DateTime.before?(at, since))
  end

  defp last(%{board_updates_cron: nil} = event, now) do
    DateTime.add(event.starts_at, div(DateTime.diff(now, event.starts_at), @day) * @day)
  end

  defp last(event, now) do
    case Cron.parse(event.board_updates_cron) do
      {:ok, cron} -> Cron.last(cron, now, event.board_updates_timezone)
      {:error, _reason} -> nil
    end
  end

  defp all_after(%{board_updates_cron: nil} = event, from) do
    played = div(DateTime.diff(from, event.starts_at), @day)

    Stream.iterate(played + 1, &(&1 + 1))
    |> Stream.map(&DateTime.add(event.starts_at, &1 * @day))
  end

  defp all_after(event, from) do
    case Cron.parse(event.board_updates_cron) do
      {:ok, cron} -> Cron.upcoming(cron, from, event.board_updates_timezone)
      {:error, _reason} -> []
    end
  end

  # The first 24 hours are day 1, up to and including the moment they are over.
  defp day(event, at), do: div(DateTime.diff(at, event.starts_at) + @day - 1, @day)
end
