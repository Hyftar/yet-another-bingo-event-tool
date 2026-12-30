defmodule YabetWeb.BingoComponents.TeamSettingsForm do
  @moduledoc """
  The settings of one team: its Discord channel, and when its board is posted there.

  `YabetWeb.EventLive.TeamSettings` handles what it sends.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import Yabet.Utils.Form, only: [blank?: 1]
  import YabetWeb.BingoComponents.ScheduleFields, only: [schedule_fields: 1]
  import YabetWeb.CoreComponents, only: [button: 1, icon: 1, input: 1]

  alias Yabet.Bingo.TeamChannel

  attr :form, Phoenix.HTML.Form, required: true
  attr :team, :map, required: true, doc: "as it is saved"
  attr :event, :map, required: true
  attr :timezone, :string, required: true, doc: "the browser's, until there is one to go by"

  def team_settings_form(assigns) do
    assigns =
      assign(assigns,
        managed?: TeamChannel.managed?(assigns.team),
        on?: Phoenix.HTML.Form.normalize_value("checkbox", assigns.form[:board_updates].value),
        chosen:
          assigns.form[:board_updates_timezone].value || assigns.event.board_updates_timezone ||
            assigns.timezone
      )

    ~H"""
    <div id={"team-settings-#{@team.id}"} class="space-y-3 rounded-box border border-base-300 p-3">
      <.form
        for={@form}
        id={"team-settings-form-#{@team.id}"}
        phx-change="validate-team"
        phx-submit="save-team"
        class="space-y-2"
      >
        <.input
          field={@form[:discord_channel_id]}
          type="text"
          autocomplete="off"
          label={dgettext("teams", "Discord channel ID")}
        />
        <.input
          field={@form[:board_updates]}
          type="checkbox"
          label={dgettext("teams", "Post this team's board to its channel")}
        />
        <.schedule_fields
          :if={@on?}
          id={"team-#{@team.id}"}
          form={@form}
          chosen={@chosen}
          event={@event}
        >
          {dgettext(
            "teams",
            "Leave the schedule blank to follow the one in the event's settings. The final board is always posted an hour after the end date."
          )}
        </.schedule_fields>

        <div class="flex gap-2">
          <.button variant="primary" class="btn btn-primary btn-sm">
            {dgettext("teams", "Save")}
          </.button>
          <button type="button" phx-click="close-team-settings" class="btn btn-sm">
            {dgettext("teams", "Cancel")}
          </button>
        </div>
      </.form>

      <div class="flex flex-wrap items-center gap-2 border-t border-base-300 pt-3">
        <button
          :if={is_nil(@team.discord_channel_id) and @event.phase != :finished}
          type="button"
          id={"create-channel-#{@team.id}"}
          phx-click="create-channels"
          phx-value-team={@team.id}
          disabled={blank?(@event.discord_guild_id)}
          class="btn btn-sm"
        >
          <.icon name="hero-hashtag" class="size-4" /> {dgettext("teams", "Create a channel")}
        </button>
        <button
          :if={@managed?}
          type="button"
          id={"set-up-channel-#{@team.id}"}
          phx-click="set-up-channel"
          phx-value-team={@team.id}
          class="btn btn-sm"
        >
          {dgettext("teams", "Add the players again")}
        </button>
        <button
          :if={@managed?}
          type="button"
          id={"delete-channel-#{@team.id}"}
          phx-click="delete-channel"
          phx-value-team={@team.id}
          class="btn btn-sm"
        >
          {dgettext("teams", "Delete the channel")}
        </button>
        <p class="text-xs text-base-content/60">{explanation(@team, @managed?)}</p>
      </div>
    </div>
    """
  end

  defp explanation(%{discord_channel_id: nil}, _managed?) do
    dgettext("teams", "Private to the team, with its players in it. Its ID is filled in above.")
  end

  defp explanation(_team, true) do
    dgettext(
      "teams",
      "Whoever joins or leaves the team is let into the channel or out of it. It can be deleted from here until somebody writes in it."
    )
  end

  defp explanation(_team, false) do
    dgettext(
      "teams",
      "This channel was not created here, so who can see it is up to you. The bot has to be allowed to post in it."
    )
  end
end
