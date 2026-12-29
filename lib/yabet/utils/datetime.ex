defmodule Yabet.Utils.DateTime do
  @moduledoc """
  Turns bingo values into the strings the admin pages show.

  Copy here goes through the `bingo` gettext domain, because these are the shared
  vocabulary of the app (dates, tile counts) rather than the wording of any one
  page. Dates go through CLDR (`Yabet.Cldr`) rather than Gettext, since what
  changes between locales is the order of the parts, not a phrase a translator
  could supply.

  Every stored datetime is UTC. The functions here take the timezone to render it
  in, defaulting to UTC so a caller with nothing better to offer still reads
  correctly, and they always name the zone they printed -- a bare "18:00" that
  might be local and might not is worse than either.
  """
  use Gettext, backend: YabetWeb.Gettext

  alias Yabet.Timezone

  @doc """
  Formats a `DateTime` as `Aug 18, 18:00 UTC`, in `timezone` and in the locale
  the page is in.
  """
  def format_datetime(at, timezone \\ Timezone.utc())

  def format_datetime(nil, _timezone), do: "--"

  def format_datetime(%DateTime{} = at, timezone) do
    at = in_zone(at, timezone)

    dgettext(
      "datetime",
      "%{datetime} %{zone}",
      datetime: localized(at, :MMMdHm),
      zone: at.zone_abbr
    )
  end

  @doc """
  Formats a `DateTime` like `format_datetime/2`, with the day of the week.

  ## Examples

      iex> Yabet.Utils.DateTime.format_weekday(~U[2026-08-18 02:00:00Z], "America/Toronto")
      "Mon, Aug 17, 22:00 EDT"

  """
  def format_weekday(%DateTime{} = at, timezone) do
    at = in_zone(at, timezone)

    dgettext(
      "datetime",
      "%{datetime} %{zone}",
      datetime: localized(at, :MMMEdHm),
      zone: at.zone_abbr
    )
  end

  @doc """
  Formats a `DateTime` as the day it falls on in `timezone`, as `Aug 18, 2026`.

  ## Examples

      iex> Yabet.Utils.DateTime.format_date(~U[2026-08-18 02:00:00Z], "America/Toronto")
      "Aug 17, 2026"

  """
  def format_date(%DateTime{} = at, timezone), do: at |> in_zone(timezone) |> localized(:yMMMd)

  @doc """
  Formats a start/end pair as a single range, as `Aug 18 to Aug 31, 2026`.

  Only the end carries the year: a range that crosses one is rare enough that
  repeating it on both ends reads as noise. The zone is not named here either,
  because the parts shown are dates -- naming a zone alongside a day would raise
  a question about the hour that is not being answered.
  """
  def format_range(from, to, timezone \\ Timezone.utc())

  def format_range(from, to, _timezone) when is_nil(from) or is_nil(to) do
    dgettext("bingo", "Dates not set")
  end

  def format_range(%DateTime{} = from, %DateTime{} = to, timezone) do
    local_from = in_zone(from, timezone)
    local_to = in_zone(to, timezone)

    dgettext(
      "bingo",
      "%{from} to %{to}, %{timezone}",
      from: localized(local_from, :MMMd),
      to: localized(local_to, :yMMMd),
      timezone: local_from.zone_abbr
    )
  end

  defp in_zone(%DateTime{} = at, timezone) do
    case Timezone.to_zone(at, timezone) do
      {:ok, converted} -> converted
      {:error, _reason} -> at
    end
  end

  # The formats are CLDR skeletons, not patterns: `:MMMdHm` asks for a month, a
  # day, an hour and a minute, and the locale decides the order and the
  # separators -- "Aug 18, 18:00" in English, "18 août, 18:00" in French. A
  # literal pattern would hold English word order in every locale, which is the
  # whole problem with `Calendar.strftime/2`.
  #
  # The locale comes from Gettext, because that is what the rest of the copy on
  # the page followed. Once a locale plug exists (see `config/config.exs`) it can
  # call `Cldr.put_locale/1` as well, and this can read the CLDR locale directly.
  defp localized(at, format) do
    locale = Gettext.get_locale(YabetWeb.Gettext)

    case Yabet.Cldr.DateTime.to_string(at, format: format, locale: locale) do
      {:ok, formatted} ->
        formatted

      # A Gettext locale `Yabet.Cldr` was not configured with. Falling back to the
      # default locale renders an English date, which beats raising on the page.
      {:error, _reason} ->
        Yabet.Cldr.DateTime.to_string!(at, format: format)
    end
  end
end
