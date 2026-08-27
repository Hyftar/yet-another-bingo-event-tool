defmodule YabetWeb.BingoFormat do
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

  @doc "How many tiles of the board are done, as `37/100 tiles`."
  def tile_progress(completed, total) do
    dgettext("bingo", "%{completed}/%{total} tiles", completed: completed, total: total)
  end

  @doc """
  Formats a `DateTime` as `Aug 18, 18:00 UTC`, in `timezone` and in the locale
  the page is in.
  """
  def format_datetime(at, timezone \\ Timezone.utc())

  def format_datetime(nil, _timezone), do: "--"

  def format_datetime(%DateTime{} = at, timezone) do
    at = in_zone(at, timezone)

    dgettext("bingo", "%{datetime} %{zone}",
      datetime: localized(at, :MMMdHm),
      zone: at.zone_abbr
    )
  end

  @doc """
  Formats a start/end pair as a single range, as `Aug 18 to Aug 31, 2026`.

  Only the end carries the year: a range that crosses one is rare enough that
  repeating it on both ends reads as noise. The zone is not named here either,
  because the parts shown are dates -- naming a zone alongside a day would raise
  a question about the hour that is not being answered.
  """
  def format_range(from, to, timezone \\ Timezone.utc())

  def format_range(nil, nil, _timezone), do: dgettext("bingo", "Dates not set")

  def format_range(%DateTime{} = from, %DateTime{} = to, timezone) do
    dgettext("bingo", "%{from} to %{to}",
      from: localized(in_zone(from, timezone), :MMMd),
      to: localized(in_zone(to, timezone), :yMMMd)
    )
  end

  defp in_zone(%DateTime{} = at, timezone) do
    case Timezone.to_zone(at, timezone) do
      {:ok, converted} -> converted
      # A zone the database does not know. It was validated on the way in, so
      # this is the belt to that braces: showing UTC beats raising on the page.
      {:error, _reason} -> at
    end
  end

  # The formats are CLDR skeletons, not patterns: `:MMMdHm` asks for a month, a
  # day, an hour and a minute, and the locale decides the order and the
  # separators -- "Aug 18, 18:00" in English, "18 aout, 18:00" in French. A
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
