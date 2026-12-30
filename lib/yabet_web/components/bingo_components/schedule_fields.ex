defmodule YabetWeb.BingoComponents.ScheduleFields do
  @moduledoc """
  When boards are posted to Discord: a cron expression and its timezone.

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

  attr :id, :string, required: true, doc: "what the ids of its elements start with"

  attr :form, Phoenix.HTML.Form,
    required: true,
    doc: "with `:board_updates_cron` and `:board_updates_timezone`"

  attr :chosen, :string, required: true, doc: "the timezone to show"

  attr :event, :map,
    required: true,
    doc: "the dates, and the schedule that a blank expression falls back to"

  slot :inner_block, required: true, doc: "the explanation"

  def schedule_fields(assigns) do
    assigns = assign(assigns, :preview, preview(assigns))

    ~H"""
    <div id={"#{@id}-schedule"} class="space-y-2">
      <div class="grid gap-x-4 gap-y-2 sm:grid-cols-2">
        <.input
          field={@form[:board_updates_cron]}
          type="text"
          maxlength="100"
          autocomplete="off"
          spellcheck="false"
          placeholder={@event.board_updates_cron || "0 20 * * *"}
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
      <p :if={@preview} id={"#{@id}-preview"} aria-live="polite" class="text-sm">
        {@preview}
      </p>
      <p class="text-xs text-base-content/60">{render_slot(@inner_block)}</p>
    </div>
    """
  end

  # Nothing until there are dates to go by, or while the expression is half typed.
  defp preview(%{form: form, event: event, chosen: timezone}) do
    cron = presence(form[:board_updates_cron].value)

    with %DateTime{} <- event.starts_at,
         %DateTime{} <- event.ends_at,
         true <- is_nil(cron) or match?({:ok, _cron}, Cron.parse(cron)) do
      event
      |> BoardUpdateSchedule.for_team(%{
        board_updates_cron: cron,
        board_updates_timezone: timezone,
        board_updates_since: nil
      })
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
