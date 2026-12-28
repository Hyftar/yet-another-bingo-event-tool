defmodule YabetWeb.DatetimeInput do
  @moduledoc """
  A datetime an admin reads and writes in their own timezone, stored in UTC.

  Everything in the database is UTC, and a `datetime-local` input has no notion
  of a zone at all: it hands back the wall clock that was typed,
  `"2026-08-29T20:30"`, and nothing else. Cast as-is that string becomes 20:30
  UTC, so an admin in Toronto who types the deadline they meant gets one four
  hours early.

  This module owns both ends of that trip, which is why the reader and the writer
  are one module rather than a component here and a helper somewhere else:

    * `datetime_input/1` renders the stored UTC value in `timezone`, and names
      the zone next to the label so it is clear what is being typed.
    * `to_utc/2` takes the wall clock that comes back and returns the instant it
      was, before the params reach Ash.

  A hidden input names every field that needs converting, so `to_utc/2` carries
  no list of its own. That is deliberate: forgetting to register a new field
  would be silent, and hours-off-by-a-timezone is exactly the bug this exists to
  prevent.

  ## What it does not do

  The zone named in the label is resolved against the value, or against now when
  the field is empty, so a label reading EDT can sit above a date in January.

  An hour daylight saving skipped is not a time, and `Yabet.Timezone.to_utc/2`
  refuses to invent one. Such a value is passed through unconverted, which means
  Ash casts it as UTC -- the one case where what is stored is not the instant the
  admin meant. It is an hour a year per zone, and stating it here beats guessing
  which side of the jump they wanted.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.CoreComponents, only: [input: 1]

  alias Yabet.Timezone

  # The name the hidden inputs are collected under. Underscored because it is
  # plumbing rather than a field of the form, and dropped by `to_utc/2` before
  # Ash ever sees the params.
  @marker "_local_datetimes"

  @doc """
  Renders a `datetime-local` input bound to a UTC field.

  ## Examples

      <.datetime_input
        field={@event_form[:registration_closes_at]}
        timezone={@timezone}
        label={dgettext("events", "Registration closes")}
      />

  """
  attr :field, Phoenix.HTML.FormField, required: true

  attr :timezone, :string,
    required: true,
    doc: "IANA zone to read and write in, from `YabetWeb.BrowserTimezone`"

  attr :label, :string, default: nil
  attr :rest, :global, include: ~w(required)

  def datetime_input(assigns) do
    local = local_value(assigns.field.value, assigns.timezone)

    assigns =
      assigns
      |> assign(:local, local)
      |> assign(:zoned_label, zoned_label(assigns.label, local, assigns.timezone))
      |> assign(:marker, "#{assigns.field.form.name}[#{@marker}][]")

    ~H"""
    <div>
      <.input field={@field} type="datetime-local" value={@local} label={@zoned_label} {@rest} />
      <input type="hidden" name={@marker} value={@field.field} />
    </div>
    """
  end

  @doc """
  Converts every field the form marked as local back to UTC.

  Call it on the params of both `phx-change` and `phx-submit`, before handing
  them to `AshPhoenix.Form`: validation compares datetimes too, so it has to see
  the same instant the save will.

  Anything it cannot read -- a half-typed value, a zone the database does not
  know, an hour daylight saving skipped -- is returned untouched for the form to
  deal with.

  ## Examples

      iex> params = %{"_local_datetimes" => ["closes_at"], "closes_at" => "2026-08-29T20:30"}
      iex> YabetWeb.DatetimeInput.to_utc(params, "America/Toronto")
      %{"closes_at" => ~U[2026-08-30 00:30:00Z]}

      iex> YabetWeb.DatetimeInput.to_utc(%{"name" => "Summer Bingo"}, "America/Toronto")
      %{"name" => "Summer Bingo"}

  """
  def to_utc(%{@marker => fields} = params, timezone) when is_list(fields) do
    params
    |> Map.delete(@marker)
    |> Map.new(fn {key, value} -> {key, maybe_to_utc(key, value, fields, timezone)} end)
  end

  def to_utc(params, _timezone), do: params

  defp maybe_to_utc(key, value, fields, timezone) do
    if key in fields, do: utc(value, timezone), else: value
  end

  defp utc(value, timezone) when is_binary(value) do
    with {:ok, naive} <- parse(value),
         {:ok, at} <- Timezone.to_utc(naive, timezone) do
      at
    else
      _unreadable -> value
    end
  end

  defp utc(value, _timezone), do: value

  # A `datetime-local` input leaves the seconds off unless it is asked for them,
  # and `NaiveDateTime.from_iso8601/1` will not parse a timestamp without them.
  defp parse(value) do
    case NaiveDateTime.from_iso8601(value) do
      {:ok, naive} -> {:ok, naive}
      {:error, _reason} -> NaiveDateTime.from_iso8601(value <> ":00")
    end
  end

  # What the input shows. A `DateTime` is UTC and gets converted; a binary is
  # whatever the admin last typed, which is already local and stays as it is.
  defp local_value(%DateTime{} = at, timezone) do
    case Timezone.to_zone(at, timezone) do
      {:ok, local} -> local
      {:error, _reason} -> at
    end
  end

  defp local_value(value, _timezone), do: value

  defp zoned_label(nil, _local, _timezone), do: nil

  defp zoned_label(label, local, timezone) do
    dgettext("components", "%{label} (%{zone})", label: label, zone: zone_abbr(local, timezone))
  end

  defp zone_abbr(%DateTime{zone_abbr: abbr}, _timezone), do: abbr

  defp zone_abbr(_value, timezone) do
    case Timezone.to_zone(DateTime.utc_now(), timezone) do
      {:ok, now} -> now.zone_abbr
      {:error, _reason} -> "UTC"
    end
  end
end
