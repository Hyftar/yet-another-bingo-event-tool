defmodule YabetWeb.BingoComponents.CompetitionPanel do
  @moduledoc """
  Where an event stands with Wise Old Man, and the buttons that create its competition or
  delete the one that was created.

  `YabetWeb.EventLive.Competition` handles what it sends.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.CoreComponents, only: [icon: 1, list: 1]

  alias Yabet.Bingo.EventCompetition

  attr :event, :map, required: true

  def competition_panel(assigns) do
    assigns = assign(assigns, :managed?, EventCompetition.managed?(assigns.event))

    ~H"""
    <div id="competition" class="card border border-base-300 bg-base-100">
      <div class="card-body gap-4">
        <h3 class="card-title text-base">{dgettext("events", "Wise Old Man")}</h3>
        <p class="text-sm text-base-content/70">
          {dgettext(
            "events",
            "Metric goals are read from a Wise Old Man competition. One created here has the teams of the event in it, and follows the changes made to them."
          )}
        </p>
        <.list>
          <:item title={dgettext("events", "Competition")}>
            <a
              :if={@event.wom_competition_id}
              id="competition-link"
              href={"https://wiseoldman.net/competitions/#{@event.wom_competition_id}"}
              target="_blank"
              rel="noopener"
              class="link"
            >
              {@event.wom_competition_id}
            </a>
            <span :if={is_nil(@event.wom_competition_id)}>
              {dgettext("events", "Not created yet")}
            </span>
          </:item>
          <:item title={dgettext("events", "Verification code")}>
            <span id="wom-code-status">
              <%= if @event.wom_verification_code_saved? do %>
                {dgettext("events", "Saved, encrypted")}
              <% else %>
                {dgettext("events", "Not set, so the players are not refreshed")}
              <% end %>
            </span>
          </:item>
        </.list>

        <div :if={@event.phase != :finished} class="flex flex-wrap items-center gap-3">
          <button
            :if={is_nil(@event.wom_competition_id)}
            type="button"
            id="create-competition"
            phx-click="create-competition"
            disabled={code_missing?(@event)}
            class="btn btn-sm"
          >
            <.icon name="hero-trophy" class="size-4" /> {dgettext("events", "Create the competition")}
          </button>
          <button
            :if={@managed?}
            type="button"
            id="delete-competition"
            phx-click="delete-competition"
            data-confirm={
              dgettext(
                "events",
                "Delete this competition from Wise Old Man? Metric goals stop counting until there is another one. It can be created again until the event ends."
              )
            }
            class="btn btn-sm"
          >
            {dgettext("events", "Delete the competition")}
          </button>
          <p id="competition-hint" class="text-xs text-base-content/60">
            {hint(@event, @managed?)}
          </p>
        </div>
      </div>
    </div>
    """
  end

  defp code_missing?(event) do
    event.wom_group_id != nil and not event.wom_group_verification_code_saved?
  end

  defp hint(_event, true) do
    dgettext(
      "events",
      "Its name, dates and teams are kept the same as here. Players without a team are not in it, and the metrics on the board are only added once the event starts."
    )
  end

  defp hint(%{wom_competition_id: id}, false) when id != nil do
    dgettext("events", "This competition was not created here, so its teams are up to you.")
  end

  defp hint(%{wom_group_id: nil}, false) do
    dgettext(
      "events",
      "It is public, and will not belong to a clan. Fill in the clan ID and its verification code below to create it under one."
    )
  end

  defp hint(event, false) do
    if code_missing?(event) do
      dgettext(
        "events",
        "Creating it under clan %{id} takes the verification code of that clan. Add it below.",
        id: event.wom_group_id
      )
    else
      dgettext("events", "It is public, and will be created under clan %{id}.",
        id: event.wom_group_id
      )
    end
  end
end
