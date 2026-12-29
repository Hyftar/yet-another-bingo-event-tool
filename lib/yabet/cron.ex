defmodule Yabet.Cron do
  @moduledoc """
  Cron expressions on the clock of a timezone.

  Oban's own parser does the matching, so what works in `config/config.exs` works
  here: five fields, or a nickname like `@daily`. As there, a day of the month and a
  day of the week both have to match when both are given.

  Oban would step through a timezone by editing the clock and leaving its offset
  alone, which is an hour out across a daylight saving change. So it only ever gets to
  see wall clocks, and `Yabet.Timezone` turns those into instants.
  """

  alias Oban.Cron.Expression
  alias Yabet.Timezone

  @type t :: Expression.t()

  @doc """
  Reads an expression that runs at most once an hour.

  More often than that is nearly always `* 20 * * *` written for `0 20 * * *`, which
  is sixty times in a row.

  ## Examples

      iex> {:ok, cron} = Yabet.Cron.parse("0 20 * * mon-fri")
      iex> Yabet.Cron.last(cron, ~U[2026-08-09 12:00:00Z], "Etc/UTC")
      ~U[2026-08-07 20:00:00Z]

      iex> Yabet.Cron.parse("* 20 * * *")
      {:error, :too_often}

      iex> Yabet.Cron.parse("every evening")
      {:error, :invalid}

  """
  @spec parse(String.t()) :: {:ok, t()} | {:error, :invalid | :too_often}
  def parse(text) do
    case text |> String.trim() |> normalize() |> Expression.parse() do
      {:ok, %{reboot?: true}} ->
        {:error, :invalid}

      {:ok, cron} ->
        if MapSet.size(cron.minutes) == 1, do: {:ok, cron}, else: {:error, :too_often}

      {:error, _exception} ->
        {:error, :invalid}
    end
  end

  # Nicknames are lower case, and names of days and months upper case.
  defp normalize("@" <> _name = nickname), do: String.downcase(nickname)
  defp normalize(fields), do: String.upcase(fields)

  @doc "The last time it ran, up to and including the minute `now` is in."
  @spec last(t(), DateTime.t(), Timezone.zone()) :: DateTime.t() | nil
  def last(cron, now, timezone) do
    with {:ok, clock} <- clock(now, timezone),
         clock = Expression.last_at(cron, DateTime.add(clock, 1, :minute)),
         {:ok, times} <- times(cron, clock, timezone) do
      # A skipped hour is made up for once the clock has moved past it.
      times |> Enum.reject(&DateTime.after?(&1, now)) |> List.last()
    else
      {:error, _reason} -> nil
    end
  end

  @doc "Every time it will run after `from`, as a stream that does not end."
  @spec upcoming(t(), DateTime.t(), Timezone.zone()) :: Enumerable.t(DateTime.t())
  def upcoming(cron, from, timezone) do
    case clock(from, timezone) do
      {:ok, clock} ->
        # From an hour back, in case that hour is about to be repeated.
        clock
        |> DateTime.add(-1, :hour)
        |> Stream.iterate(&Expression.next_at(cron, &1))
        |> Stream.drop(1)
        |> Stream.flat_map(fn clock ->
          {:ok, times} = times(cron, clock, timezone)
          times
        end)
        |> Stream.filter(&DateTime.after?(&1, from))
        # A skipped hour lands on the one after it, which may be a time of its own.
        |> Stream.dedup()

      {:error, _reason} ->
        []
    end
  end

  # What the clocks in `timezone` say, passed off as UTC.
  defp clock(at, timezone) do
    with {:ok, local} <- Timezone.to_zone(at, timezone) do
      {:ok, local |> DateTime.to_naive() |> DateTime.from_naive!(Timezone.utc())}
    end
  end

  # A time that daylight saving skipped runs an hour later by the clock, which is when
  # it would have been. One that it repeated runs once, unless it is there for every
  # hour: two hours between hourly runs would be a gap.
  defp times(cron, clock, timezone) do
    naive = DateTime.to_naive(clock)

    case Timezone.readings(naive, timezone) do
      {:ok, [first, _second] = both} ->
        {:ok, if(MapSet.size(cron.hours) == 24, do: both, else: [first])}

      {:error, :nonexistent_wall_clock} ->
        naive |> NaiveDateTime.add(1, :hour) |> Timezone.readings(timezone)

      result ->
        result
    end
  end
end
