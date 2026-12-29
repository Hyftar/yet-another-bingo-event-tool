defmodule YabetWeb.BingoComponents.BoardUpdateFields do
  @moduledoc """
  Whether an event posts its boards to Discord, and when.

  Lists the next few posts under the inputs as they are typed, because that is the only
  way to tell a cron expression that is valid from one that is meant.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import Yabet.Utils.DateTime, only: [format_weekday: 2]
  import YabetWeb.CoreComponents, only: [input: 1]

  alias Yabet.Bingo.BoardUpdateSchedule
  alias Yabet.Cron
  alias Yabet.Timezone

  @shown 3

  attr :form, Phoenix.HTML.Form, required: true

  attr :timezone, :string,
    required: true,
    doc: "the browser's, for an event that has not been given one"

  def board_update_fields(assigns) do
    chosen = assigns.form[:board_updates_timezone].value || assigns.timezone

    assigns =
      assigns
      |> assign(
        :on?,
        Phoenix.HTML.Form.normalize_value("checkbox", assigns.form[:board_updates].value)
      )
      |> assign(:chosen, chosen)
      |> assign(:preview, preview(assigns.form, chosen))

    ~H"""
    <.input
      field={@form[:board_updates]}
      type="checkbox"
      label={dgettext("events", "Post every team's board to that channel")}
    />
    <div :if={@on?} id="board-update-schedule" class="space-y-2">
      <div class="grid gap-x-4 gap-y-2 sm:grid-cols-2">
        <.input
          field={@form[:board_updates_cron]}
          type="text"
          maxlength="100"
          autocomplete="off"
          spellcheck="false"
          placeholder="0 20 * * *"
          class="w-full input font-mono"
          label={dgettext("events", "Schedule (cron expression)")}
        />
        <.input
          field={@form[:board_updates_timezone]}
          type="select"
          value={@chosen}
          options={zones(@chosen)}
          label={dgettext("events", "Timezone of the schedule")}
        />
      </div>
      <p :if={@preview} id="board-update-preview" aria-live="polite" class="text-sm">
        {@preview}
      </p>
      <p class="text-xs text-base-content/60">
        {dgettext(
          "events",
          "Minute, hour, day of the month, month and day of the week: 0 20 * * * is every day at 20:00, and 0 9,21 * * 1-5 is 9:00 and 21:00 on weekdays. Leave it blank for every 24 hours from the start of the event. The final boards are always posted an hour after the end date."
        )}
      </p>
    </div>
    """
  end

  # Nothing until there are dates to go by, or while the expression is half typed.
  defp preview(form, timezone) do
    cron = presence(form[:board_updates_cron].value)

    with %DateTime{} = starts_at <- form[:starts_at].value,
         %DateTime{} = ends_at <- form[:ends_at].value,
         true <- is_nil(cron) or match?({:ok, _cron}, Cron.parse(cron)) do
      %{
        starts_at: starts_at,
        ends_at: ends_at,
        board_updates_cron: cron,
        board_updates_timezone: timezone
      }
      |> BoardUpdateSchedule.upcoming(DateTime.utc_now(), @shown)
      |> describe(timezone)
    else
      _incomplete -> nil
    end
  end

  defp describe([], _timezone) do
    dgettext("events", "Nothing is due before the event ends, other than the final boards.")
  end

  defp describe(times, timezone) do
    dgettext("events", "Next: %{times}",
      times: Enum.map_join(times, " / ", &format_weekday(&1, timezone))
    )
  end

  defp presence(value) when is_binary(value), do: if(String.trim(value) != "", do: value)
  defp presence(_value), do: nil

  # Browsers can report an older name for a zone, which is not on the list.
  defp zones(chosen), do: Enum.uniq([chosen, Timezone.utc() | Timezone.all()])
end
