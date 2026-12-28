defmodule YabetWeb.DashboardLive do
  @moduledoc """
  The admin landing page: what is running right now, and where the work is.

  The one thing this page has to answer at a glance is "which events have
  submissions waiting on me". Those events sort first and are outlined; see
  `YabetWeb.BingoComponents.EventCard.event_card/1`.
  """

  use YabetWeb, :live_view

  alias Yabet.Bingo
  alias Yabet.Bingo.SubmissionNotifier

  @loads [:phase, :team_count, :participant_count, :pending_submissions]

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    if connected?(socket), do: SubmissionNotifier.subscribe()

    socket
    |> assign(:page_title, dgettext("dashboard", "Dashboard"))
    |> load_events()
    |> wrap(:ok)
  end

  @impl Phoenix.LiveView
  def handle_info(:submissions_changed, socket), do: socket |> load_events() |> wrap(:noreply)

  defp load_events(socket) do
    assign(socket, events: events(socket), needs_review: needs_review(socket))
  end

  # Everything still ahead or under way, and the last few that are over.
  defp events(socket) do
    list_events(socket, filter: [ended?: false]) ++
      list_events(socket, filter: [ended?: true], limit: 3)
  end

  defp list_events(socket, query) do
    Bingo.list_events!(
      load: @loads,
      query: [sort: [starts_at: :desc]] ++ query,
      actor: socket.assigns.current_user
    )
  end

  # Its own query rather than a filter over `events/1`, which only holds the last
  # few finished ones: an old event with something left to review is exactly what this is for.
  defp needs_review(socket) do
    Bingo.list_events_awaiting_review!(load: @loads, actor: socket.assigns.current_user)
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
          <.button id="new-event" variant="primary" navigate={~p"/app/events/new"}>
            <.icon name="hero-plus" class="size-4" /> {dgettext("dashboard", "New event")}
          </.button>
        </:actions>
      </.header>

      <div class="grid gap-4 sm:grid-cols-3">
        <.summary_tile
          label={dgettext("dashboard", "Awaiting review")}
          value={total_pending(@needs_review)}
          hint={dgettext("dashboard", "Across all events")}
          emphasis={total_pending(@needs_review) > 0}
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
          <span :if={@needs_review != []} class="badge badge-warning badge-sm">
            {length(@needs_review)}
          </span>
          <.link navigate={~p"/app/submissions"} class="link link-hover ml-auto text-sm">
            {dgettext("dashboard", "Open review queue")}
          </.link>
        </div>

        <div :if={@needs_review != []} class="grid gap-4 lg:grid-cols-2">
          <.event_card
            :for={event <- @needs_review}
            timezone={@timezone}
            event={event}
            navigate={~p"/app/events/#{event.id}"}
          />
        </div>

        <.empty_state
          :if={@needs_review == []}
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
          {dgettext("dashboard", "An event that is open for registration starts on its start date.")}
        </.empty_state>
      </section>

      <section id="upcoming" class="space-y-4">
        <h2 class="text-lg font-semibold tracking-tight">
          {dgettext("dashboard", "Upcoming")}
        </h2>

        <div :if={upcoming(@events) != []} class="grid gap-4 lg:grid-cols-2">
          <.event_card
            :for={event <- upcoming(@events)}
            timezone={@timezone}
            event={event}
            navigate={~p"/app/events/#{event.id}"}
          />
        </div>

        <.empty_state
          :if={upcoming(@events) == []}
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
  defp by_status(events, status), do: Enum.filter(events, &(&1.phase == status))

  defp upcoming(events), do: Enum.filter(events, &(&1.phase in [:draft, :open]))

  defp total_pending(events), do: events |> Enum.map(& &1.pending_submissions) |> Enum.sum()
end
