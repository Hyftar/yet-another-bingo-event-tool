defmodule YabetWeb.SubmissionReviewLive do
  @moduledoc """
  The review queue: every drop submission waiting on an admin decision.

  Submissions arrive from Discord, so each row carries the message it came from.
  Reviewing is meant to be fast: pick a row, look at the screenshot, approve or
  reject.
  """

  use YabetWeb, :live_view

  alias YabetWeb.PlaceholderData

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    # TODO: replace with `Yabet.Bingo.list_submissions!(:pending, actor: ...)` and
    # switch to `stream/3` so approving a row can remove it without re-reading
    # the whole queue.
    submissions = PlaceholderData.pending_submissions()

    socket
    |> assign(:page_title, dgettext("submissions", "Submissions"))
    |> assign(:submissions, submissions)
    |> assign(:event_filter, "all")
    |> assign(:selected, List.first(submissions))
    |> wrap(:ok)
  end

  @impl Phoenix.LiveView
  def handle_event("select", %{"id" => id}, socket) do
    socket
    |> assign(:selected, find(socket.assigns.submissions, id))
    |> wrap(:noreply)
  end

  def handle_event("filter", %{"event_id" => event_id}, socket) do
    socket
    |> assign(:event_filter, event_id)
    |> wrap(:noreply)
  end

  # TODO: call `Yabet.Bingo.approve_submission/2` (an Ash update action with a
  # policy that only admins pass), then broadcast on PubSub so the dashboard
  # counts and the event page follow along. Same for "reject", which also needs
  # a reason so the bot can tell the player why.
  def handle_event("approve", %{"id" => _id}, socket) do
    socket
    |> put_flash(:error, dgettext("submissions", "Approving is not implemented yet."))
    |> wrap(:noreply)
  end

  def handle_event("reject", %{"id" => _id}, socket) do
    socket
    |> put_flash(:error, dgettext("submissions", "Rejecting is not implemented yet."))
    |> wrap(:noreply)
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <Layouts.Admin.shell flash={@flash} current_user={@current_user} active={:submissions}>
      <.header>
        {dgettext("submissions", "Review queue")}
        <:subtitle>
          {dgettext("submissions", "Drop submissions posted in Discord, oldest first.")}
        </:subtitle>
        <:actions>
          <%!-- TODO: bind to a real filter once submissions can be queried by event. --%>
          <form id="event-filter" phx-change="filter">
            <select name="event_id" class="select select-sm select-bordered">
              <option value="all" selected={@event_filter == "all"}>
                {dgettext("submissions", "All events")}
              </option>
              <option :for={event <- PlaceholderData.events()} value={event.id}>
                {event.name}
              </option>
            </select>
          </form>
        </:actions>
      </.header>

      <.empty_state
        :if={@submissions == []}
        title={dgettext("submissions", "Queue is empty")}
        icon="hero-check-circle"
      >
        {dgettext(
          "submissions",
          "New submissions show up here as soon as a player posts one in Discord."
        )}
      </.empty_state>

      <div :if={@submissions != []} class="grid gap-6 lg:grid-cols-5">
        <%!-- Queue --%>
        <div class="lg:col-span-2">
          <ul class="divide-y divide-base-200 overflow-hidden rounded-box border border-base-300">
            <li :for={submission <- @submissions}>
              <button
                type="button"
                phx-click="select"
                phx-value-id={submission.id}
                class={[
                  "flex w-full flex-col gap-1 px-4 py-3 text-left hover:bg-base-200",
                  @selected && @selected.id == submission.id && "bg-base-200"
                ]}
              >
                <span class="flex items-center justify-between gap-2">
                  <span class="font-medium">{submission.tile}</span>
                  <span class="badge badge-ghost badge-sm">
                    {dngettext("bingo", "%{count} pt", "%{count} pts", submission.points)}
                  </span>
                </span>
                <span class="text-xs text-base-content/60">
                  {submission.player} &middot; {submission.team}
                </span>
                <span class="text-xs text-base-content/50">
                  {submission.event_name} &middot; {format_datetime(
                    submission.submitted_at,
                    @timezone
                  )}
                </span>
              </button>
            </li>
          </ul>
        </div>

        <%!-- Detail --%>
        <div :if={@selected} class="lg:col-span-3">
          <div class="card border border-base-300 bg-base-100">
            <div class="card-body gap-5">
              <div class="flex items-start justify-between gap-4">
                <div class="space-y-1">
                  <h2 class="card-title text-base">{@selected.tile}</h2>
                  <p class="text-sm text-base-content/60">
                    {@selected.event_name} &middot; {@selected.team}
                  </p>
                </div>
                <span class="badge badge-warning badge-sm">
                  {dgettext("submissions", "Pending")}
                </span>
              </div>

              <%!-- TODO: render the real screenshot. Decide first where images live:
              re-serving the Discord CDN URL is free but the links expire, so the
              likely answer is copying the attachment into object storage at
              submission time and storing that key on the submission. --%>
              <div class="flex h-64 items-center justify-center rounded-box border border-dashed border-base-300 bg-base-200/50">
                <div class="text-center">
                  <.icon name="hero-photo" class="mx-auto size-8 text-base-content/30" />
                  <p class="mt-2 text-sm text-base-content/60">
                    {dgettext("submissions", "Screenshot goes here")}
                  </p>
                </div>
              </div>

              <.list>
                <:item title={dgettext("bingo", "Player")}>{@selected.player}</:item>
                <:item title={dgettext("bingo", "Team")}>{@selected.team}</:item>
                <:item title={dgettext("submissions", "Submitted")}>
                  {format_datetime(@selected.submitted_at, @timezone)}
                </:item>
                <:item title={dgettext("submissions", "Source")}>
                  <a href={@selected.discord_message_url} class="link link-hover text-sm">
                    {dgettext("submissions", "Open the Discord message")}
                  </a>
                </:item>
              </.list>

              <%!-- TODO: a rejection needs a reason the bot can relay back to the
              player. Add a textarea here, or a modal, before wiring the action up. --%>
              <div class="card-actions justify-end">
                <.button phx-click="reject" phx-value-id={@selected.id}>
                  <.icon name="hero-x-mark" class="size-4" /> {dgettext("submissions", "Reject")}
                </.button>
                <.button variant="primary" phx-click="approve" phx-value-id={@selected.id}>
                  <.icon name="hero-check" class="size-4" /> {dgettext("submissions", "Approve")}
                </.button>
              </div>
            </div>
          </div>
        </div>
      </div>

      <%!--
      TODO: worth adding here once there is data behind it:
        - keyboard shortcuts (j/k to move, a/r to decide), the queue is the one
          place where throughput matters
        - duplicate detection: two players on the same team claiming one tile
        - an audit trail of who decided what, and when
      --%>
    </Layouts.Admin.shell>
    """
  end

  defp find(submissions, id), do: Enum.find(submissions, &(&1.id == id))
end
