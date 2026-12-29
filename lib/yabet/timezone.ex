defmodule Yabet.Timezone do
  @moduledoc """
  Moving datetimes between UTC and a named IANA timezone.

  Everything the app stores is UTC: WOM reports UTC, Discord timestamps are UTC,
  and the temporal tables in `Yabet.Osrs` compare instants. A timezone only ever
  enters at the edges -- rendering a page for an admin whose browser reported one
  (`YabetWeb.BrowserTimezone`), or reading a wall-clock time someone typed into a
  form -- so conversion lives in one place rather than at each of those edges.

  Zone names are IANA identifiers, `"America/Toronto"` and the like. They arrive
  from browsers and from forms, so treat every one as untrusted and let
  `known?/1` or the error tuple from a conversion decide, rather than assuming.
  """

  @utc "Etc/UTC"
  # Not Timex: it reads the sign of `Etc/GMT+5` the wrong way around, and takes offsets
  # like `+05:00` for zones.
  @database Tzdata.TimeZoneDatabase

  @type zone :: String.t()
  @type error :: :unknown_time_zone | :nonexistent_wall_clock

  @doc "The zone everything is stored in, for defaults and for comparisons."
  def utc, do: @utc

  @doc """
  Whether `timezone` is an IANA zone the database knows.

  Anything that is not a binary is not, which is what makes this safe to point at
  a raw parameter.

  ## Examples

      iex> Yabet.Timezone.known?("America/Toronto")
      true

      iex> Yabet.Timezone.known?("Middle/Earth")
      false

      iex> Yabet.Timezone.known?(nil)
      false

  """
  def known?(timezone) when is_binary(timezone), do: Tzdata.zone_exists?(timezone)
  def known?(_timezone), do: false

  @doc "The current name of every zone, for picking one from a list."
  @spec all() :: [zone()]
  def all, do: Tzdata.canonical_zone_list()

  @doc """
  Moves an instant into `timezone`, keeping the moment and changing the clock.

  ## Examples

      iex> {:ok, at} = Yabet.Timezone.to_zone(~U[2026-08-18 18:00:00Z], "America/Toronto")
      iex> {at.hour, at.zone_abbr}
      {14, "EDT"}

      iex> Yabet.Timezone.to_zone(~U[2026-08-18 18:00:00Z], "Middle/Earth")
      {:error, :unknown_time_zone}

  """
  @spec to_zone(DateTime.t(), zone()) :: {:ok, DateTime.t()} | {:error, error()}
  def to_zone(%DateTime{} = at, timezone) do
    case DateTime.shift_zone(at, timezone, @database) do
      {:ok, converted} -> {:ok, converted}
      {:error, _reason} -> {:error, :unknown_time_zone}
    end
  end

  @doc """
  Moves a datetime that carries a zone back to UTC.

  ## Examples

      iex> {:ok, at} = Yabet.Timezone.to_zone(~U[2026-08-18 18:00:00Z], "Australia/Sydney")
      iex> Yabet.Timezone.to_utc(at)
      {:ok, ~U[2026-08-18 18:00:00Z]}

  """
  @spec to_utc(DateTime.t()) :: {:ok, DateTime.t()} | {:error, error()}
  def to_utc(%DateTime{} = at), do: to_zone(at, @utc)

  @doc """
  Reads a wall-clock time as it would have been read in `timezone`, in UTC.

  This is the direction a form takes: someone picks "18:00" meaning six in the
  evening where they are, and what gets stored is the instant that was.

  Two dates do not survive the round trip. An hour that a DST jump forward
  skipped never happened, and is an error. An hour a jump back repeated happened
  twice, and this takes the first of the two -- the one still on summer time --
  because that is the reading of "01:30" someone writing it down would have meant.

  ## Examples

      iex> Yabet.Timezone.to_utc(~N[2026-08-18 14:00:00], "America/Toronto")
      {:ok, ~U[2026-08-18 18:00:00Z]}

      iex> Yabet.Timezone.to_utc(~N[2026-11-01 01:30:00], "America/Toronto")
      {:ok, ~U[2026-11-01 05:30:00Z]}

      iex> Yabet.Timezone.to_utc(~N[2026-03-08 02:30:00], "America/Toronto")
      {:error, :nonexistent_wall_clock}

      iex> Yabet.Timezone.to_utc(~N[2026-08-18 14:00:00], "Middle/Earth")
      {:error, :unknown_time_zone}

  """
  @spec to_utc(NaiveDateTime.t(), zone()) :: {:ok, DateTime.t()} | {:error, error()}
  def to_utc(%NaiveDateTime{} = at, timezone) do
    with {:ok, [first | _second]} <- readings(at, timezone), do: {:ok, first}
  end

  @doc """
  Every instant a wall clock in `timezone` showed this time, in UTC and in order.

  That is one, or two for an hour that a jump back repeated. The errors are those of
  `to_utc/2`.

  ## Examples

      iex> Yabet.Timezone.readings(~N[2026-11-01 01:30:00], "America/Toronto")
      {:ok, [~U[2026-11-01 05:30:00Z], ~U[2026-11-01 06:30:00Z]]}

  """
  @spec readings(NaiveDateTime.t(), zone()) :: {:ok, [DateTime.t(), ...]} | {:error, error()}
  def readings(%NaiveDateTime{} = at, timezone) do
    case DateTime.from_naive(at, timezone, @database) do
      {:ok, at} -> {:ok, [utc!(at)]}
      {:ambiguous, first, second} -> {:ok, [utc!(first), utc!(second)]}
      {:gap, _before, _after} -> {:error, :nonexistent_wall_clock}
      {:error, _reason} -> {:error, :unknown_time_zone}
    end
  end

  defp utc!(at), do: DateTime.shift_zone!(at, @utc, @database)
end
