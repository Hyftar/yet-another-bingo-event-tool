defmodule YabetWeb.BingoComponents.EventCard do
  @moduledoc """
  One event, as shown on the dashboard.

  TODO: `event_card/1` takes a plain map because there is no `Yabet.Bingo.Event`
  struct yet. Once resources exist, tighten the `attr` type and drop the
  defensive `Map.get/3` calls.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.BingoComponents.StatusBadge, only: [status_badge: 1]
  import Yabet.Utils.DateTime, only: [format_range: 3]
  import YabetWeb.CoreComponents, only: [icon: 1]

  @doc """
  Renders one event card.

  Events with submissions waiting are outlined and carry a count, so a glance at
  the dashboard is enough to know where the work is.

  `team_count` and `participant_count` are aggregates and have to be loaded.
  Tiles and submissions have no resource yet, so those counts are read
  defensively and the parts of the card that show them are left out entirely
  rather than rendered as a permanent zero -- an empty progress bar on every card
  would read as "no progress", which is a different claim from "no board".
  """
  attr :event, :map, required: true
  attr :navigate, :any, required: true, doc: "where clicking through leads"

  attr :timezone, :string,
    default: "Etc/UTC",
    doc: "IANA zone the dates are rendered in, from `YabetWeb.BrowserTimezone`"

  def event_card(assigns) do
    assigns =
      assigns
      |> assign(:awaiting, Map.get(assigns.event, :pending_submissions, 0))
      |> assign(:tiles_completed, Map.get(assigns.event, :tiles_completed, 0))
      |> assign(:tiles_total, Map.get(assigns.event, :tiles_total, 0))

    ~H"""
    <.link
      navigate={@navigate}
      class={[
        "card border bg-base-100 transition hover:bg-base-200",
        if(@awaiting > 0, do: "border-warning border-2", else: "border-base-300")
      ]}
    >
      <div class="card-body gap-4">
        <div class="flex items-start justify-between gap-4">
          <div class="space-y-1">
            <h3 class="card-title text-base">{@event.name}</h3>
            <p class="text-xs text-base-content/60">
              {format_range(@event.starts_at, @event.ends_at, @timezone)}
            </p>
          </div>
          <.status_badge status={@event.status} />
        </div>

        <div :if={@awaiting > 0} class="flex items-center gap-2 text-sm font-medium text-warning">
          <.icon name="hero-inbox-arrow-down" class="size-4" />
          {dngettext(
            "bingo",
            "1 submission to review",
            "%{count} submissions to review",
            @awaiting
          )}
        </div>

        <div class="flex flex-wrap gap-x-6 gap-y-1 text-xs text-base-content/70">
          <span>{dngettext("bingo", "%{count} team", "%{count} teams", @event.team_count)}</span>
          <span>
            {dngettext("bingo", "%{count} player", "%{count} players", @event.participant_count)}
          </span>
          <span :if={@tiles_total > 0}>
            {dgettext(
              "bingo",
              "%{completed}/%{total} tiles",
              completed: @tiles_completed,
              total: @tiles_total
            )}
          </span>
        </div>

        <progress
          :if={@tiles_total > 0}
          class="progress progress-primary w-full"
          value={@tiles_completed}
          max={@tiles_total}
        />
      </div>
    </.link>
    """
  end
end
