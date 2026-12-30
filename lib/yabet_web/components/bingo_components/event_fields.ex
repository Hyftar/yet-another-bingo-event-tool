defmodule YabetWeb.BingoComponents.EventFields do
  @moduledoc """
  The inputs of an event, shared by the page that creates one and the settings
  tab that changes it.

  Pass the submitted params through `YabetWeb.EventParams.clean/2`.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.BingoComponents.BoardUpdateFields, only: [board_update_fields: 1]
  import YabetWeb.BingoComponents.CompetitionFields, only: [competition_fields: 1]
  import YabetWeb.BingoComponents.GpAmount, only: [gp_amount: 1]
  import YabetWeb.CoreComponents, only: [input: 1]
  import YabetWeb.DatetimeInput, only: [datetime_input: 1]

  attr :form, Phoenix.HTML.Form, required: true
  attr :timezone, :string, required: true

  attr :code_saved?, :boolean,
    default: false,
    doc: "whether the event has a Wise Old Man verification code already"

  attr :group_code_saved?, :boolean,
    default: false,
    doc: "whether it has the code of a clan already"

  def event_fields(assigns) do
    ~H"""
    <div class="grid gap-x-4 gap-y-2 sm:grid-cols-2">
      <div class="sm:col-span-2">
        <.input
          field={@form[:name]}
          type="text"
          required
          maxlength="255"
          label={dgettext("events", "Name")}
        />
      </div>
      <.datetime_input
        field={@form[:starts_at]}
        required
        timezone={@timezone}
        label={dgettext("events", "Starts")}
      />
      <.datetime_input
        field={@form[:ends_at]}
        required
        timezone={@timezone}
        label={dgettext("events", "Ends")}
      />
      <.datetime_input
        field={@form[:registration_closes_at]}
        timezone={@timezone}
        label={dgettext("events", "Registration closes")}
      />
      <.input
        field={@form[:max_accounts_per_participant]}
        type="number"
        min="1"
        step="1"
        label={dgettext("events", "Accounts per player (blank for no limit)")}
      />
      <div>
        <.input
          field={@form[:prize_pool]}
          type="number"
          min="0"
          step="1"
          label={dgettext("events", "Prize pool (gp)")}
        />
        <.gp_amount id="prize-pool-amount" value={@form[:prize_pool].value} class="-mt-1 block" />
      </div>
    </div>

    <.competition_fields
      form={@form}
      code_saved?={@code_saved?}
      group_code_saved?={@group_code_saved?}
    />

    <p class="mt-4 mb-2 text-sm text-base-content/70">
      {dgettext(
        "events",
        "The server slash commands are answered in, and the channel the registration announcement is posted to. Both are snowflakes: turn on Developer Mode in Discord, then right click the server or channel and Copy ID."
      )}
    </p>
    <div class="grid gap-x-4 gap-y-2 sm:grid-cols-2">
      <.input
        field={@form[:discord_guild_id]}
        type="text"
        label={dgettext("events", "Server ID")}
      />
      <.input
        field={@form[:discord_channel_id]}
        type="text"
        label={dgettext("events", "Announcement channel ID")}
      />
    </div>

    <.board_update_fields form={@form} timezone={@timezone} />
    """
  end
end
