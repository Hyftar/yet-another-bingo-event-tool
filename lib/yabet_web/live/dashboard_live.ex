defmodule YabetWeb.DashboardLive do
  @moduledoc """
  The admin landing page: what is running right now, and where the work is.

  The one thing this page has to answer at a glance is "which events have
  submissions waiting on me". Those events sort first and are outlined; see
  `YabetWeb.BingoComponents.EventCard.event_card/1`.
  """

  use YabetWeb, :live_view

  alias Yabet.Bingo

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    # TODO: subscribe to a `Phoenix.PubSub` topic that `Yabet.Bingo` broadcasts on
    # when a submission is created or reviewed, so the counts move without a
    # refresh. Handle it in `handle_info/2` below.
    #
    #     if connected?(socket), do: Phoenix.PubSub.subscribe(Yabet.PubSub, "submissions")

    socket
    |> assign(:page_title, dgettext("dashboard", "Dashboard"))
    |> assign(:events, events(socket))
    |> wrap(:ok)
  end

  defp events(socket) do
    Bingo.list_events!(
      load: [:team_count, :participant_count],
      query: [sort: [starts_at: :desc], limit: 3],
      actor: socket.assigns.current_user
    )
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <Layouts.Admin.shell flash={@flash} current_user={@current_user} active={:dashboard}>
      <.header>
        {dgettext("dashboard", "Dashboard")}
        <:subtitle>
          {dgettext("dashboard", "Events you are running, and what needs a decision.")}
        </:subtitle>
        <:actions>
          <%!-- TODO: open the event creation form. Nothing to create against yet. --%>
          <.button variant="primary" disabled>
            <.icon name="hero-plus" class="size-4" /> {dgettext("dashboard", "New event")}
          </.button>
        </:actions>
      </.header>

      <div class="grid gap-4 sm:grid-cols-3">
        <.summary_tile
          label={dgettext("dashboard", "Awaiting review")}
          value={total_pending(@events)}
          hint={dgettext("dashboard", "Across all running events")}
          emphasis={total_pending(@events) > 0}
        />
        <.summary_tile
          label={dgettext("dashboard", "Running events")}
          value={length(by_status(@events, :running))}
          hint={dgettext("dashboard", "Live right now")}
        />
        <.summary_tile
          label={dgettext("dashboard", "Open for registration")}
          value={length(by_status(@events, :open))}
          hint={dgettext("dashboard", "Not started yet")}
        />
      </div>

      <%!-- Events with submissions waiting come first: this is the whole point of
      the page, so it gets its own section rather than a sort order. --%>
      <section id="needs-review" class="space-y-4">
        <div class="flex items-center gap-3">
          <h2 class="text-lg font-semibold tracking-tight">
            {dgettext("dashboard", "Needs review")}
          </h2>
          <span :if={needs_review(@events) != []} class="badge badge-warning badge-sm">
            {length(needs_review(@events))}
          </span>
          <.link navigate={~p"/app/submissions"} class="link link-hover ml-auto text-sm">
            {dgettext("dashboard", "Open review queue")}
          </.link>
        </div>

        <div :if={needs_review(@events) != []} class="grid gap-4 lg:grid-cols-2">
          <.event_card
            :for={event <- needs_review(@events)}
            timezone={@timezone}
            event={event}
            navigate={~p"/app/events/#{event.id}"}
          />
        </div>

        <.empty_state
          :if={needs_review(@events) == []}
          title={dgettext("dashboard", "Nothing waiting")}
          icon="hero-check"
        >
          {dgettext("dashboard", "Every submission has been reviewed.")}
        </.empty_state>
      </section>

      <section id="running" class="space-y-4">
        <h2 class="text-lg font-semibold tracking-tight">
          {dgettext("dashboard", "Running")}
        </h2>

        <div :if={by_status(@events, :running) != []} class="grid gap-4 lg:grid-cols-2">
          <.event_card
            :for={event <- by_status(@events, :running)}
            timezone={@timezone}
            event={event}
            navigate={~p"/app/events/#{event.id}"}
          />
        </div>

        <.empty_state
          :if={by_status(@events, :running) == []}
          title={dgettext("dashboard", "No event is running")}
          icon="hero-calendar"
        >
          {dgettext("dashboard", "Start one from an event that is open for registration.")}
        </.empty_state>
      </section>

      <section id="upcoming" class="space-y-4">
        <h2 class="text-lg font-semibold tracking-tight">
          {dgettext("dashboard", "Upcoming")}
        </h2>

        <div :if={by_status(@events, :open) != []} class="grid gap-4 lg:grid-cols-2">
          <.event_card
            :for={event <- by_status(@events, :open)}
            timezone={@timezone}
            event={event}
            navigate={~p"/app/events/#{event.id}"}
          />
        </div>

        <.empty_state
          :if={by_status(@events, :open) == []}
          title={dgettext("dashboard", "Nothing scheduled")}
          icon="hero-calendar-days"
        >
          {dgettext("dashboard", "Create an event to open registration.")}
        </.empty_state>
      </section>

      <section :if={by_status(@events, :finished) != []} id="finished" class="space-y-4">
        <h2 class="text-lg font-semibold tracking-tight">
          {dgettext("dashboard", "Finished")}
        </h2>

        <ul class="divide-y divide-base-200 rounded-box border border-base-300">
          <li :for={event <- by_status(@events, :finished)}>
            <.link
              navigate={~p"/app/events/#{event.id}"}
              class="flex items-center justify-between gap-4 px-4 py-3 hover:bg-base-200"
            >
              <span class="font-medium">{event.name}</span>
              <span class="text-xs text-base-content/60">
                {format_range(event.starts_at, event.ends_at, @timezone)}
              </span>
            </.link>
          </li>
        </ul>
      </section>

      <%!--
      TODO: worth adding here once there is data behind it:
        - a per-team standings snapshot for the event closest to finishing
        - the last WOM sync time per event, so a stalled poller is visible
        - a warning when an event has no Discord channel or webhook configured
      --%>
    </Layouts.Admin.shell>
    """
  end

  # TODO: this belongs in a `Yabet.Bingo` read action; filtering a full list in
  # the view only works while the list is tiny.
  defp by_status(events, status), do: Enum.filter(events, &(&1.status == status))

  # TODO: both of these become an aggregate on the event once
  # `Yabet.Bingo.Submission` exists. Until then there is nothing to review, and
  # saying zero is the honest answer rather than a placeholder.
  defp needs_review(_events), do: []

  defp total_pending(_events), do: 0
end
