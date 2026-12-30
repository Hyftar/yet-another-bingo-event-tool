defmodule YabetWeb.BingoComponents.BoardUpdateFields do
  @moduledoc """
  Whether an event posts its boards to the announcement channel, and when.

  The schedule is there either way, since the teams with a channel of their own follow it
  too unless they have one themselves.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.BingoComponents.ScheduleFields, only: [schedule_fields: 1]
  import YabetWeb.CoreComponents, only: [input: 1]

  attr :form, Phoenix.HTML.Form, required: true

  attr :timezone, :string,
    required: true,
    doc: "the browser's, for an event that has not been given one"

  def board_update_fields(assigns) do
    assigns =
      assign(assigns, :chosen, assigns.form[:board_updates_timezone].value || assigns.timezone)

    ~H"""
    <.input
      field={@form[:board_updates]}
      type="checkbox"
      label={dgettext("events", "Post every team's board to that channel")}
    />
    <.schedule_fields
      id="board-update"
      form={@form}
      chosen={@chosen}
      event={
        %{
          starts_at: @form[:starts_at].value,
          ends_at: @form[:ends_at].value,
          board_updates_cron: nil,
          board_updates_timezone: @chosen,
          board_updates_since: nil
        }
      }
    >
      {dgettext(
        "events",
        "Minute, hour, day of the month, month and day of the week: 0 20 * * * is every day at 20:00, and 0 9,21 * * 1-5 is 9:00 and 21:00 on weekdays. Leave it blank for every 24 hours from the start of the event. Teams with a channel of their own get their board there at the same times, unless they have another schedule. The final boards are always posted an hour after the end date."
      )}
    </.schedule_fields>
    """
  end
end
