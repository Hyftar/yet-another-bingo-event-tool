defmodule YabetWeb.SubmissionReviewLive do
  @moduledoc """
  The review queue: say which goal a submission is for, and whether it counts.

  Submissions arrive from Discord knowing only whose they are. Deciding one moves
  on to the next, so a backlog can be worked through without going back to the
  list. Decided submissions stay reachable under their own tab, because undoing a
  decision is an ordinary part of sorting out duplicates.
  """

  use YabetWeb, :live_view

  alias Yabet.Bingo
  alias Yabet.Bingo.RequirementTree
  alias Yabet.Bingo.SubmissionNotifier

  @statuses %{"pending" => :pending, "approved" => :approved, "rejected" => :rejected}

  @loads [
    :event,
    :team,
    :reviewed_by,
    participant: [:accounts],
    requirement: [:item, :tile]
  ]

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    if connected?(socket), do: SubmissionNotifier.subscribe()

    socket
    |> assign(:page_title, dgettext("submissions", "Submissions"))
    |> assign(:events, Bingo.list_events!(actor: socket.assigns.current_user))
    |> assign(selected: nil, submissions: [])
    |> wrap(:ok)
  end

  @impl Phoenix.LiveView
  def handle_params(params, _uri, socket) do
    socket
    |> assign(:status, Map.get(@statuses, params["status"], :pending))
    |> assign(:event_id, known_event_id(socket, params["event_id"]))
    |> assign(:selected, nil)
    |> refresh()
    |> wrap(:noreply)
  end

  @impl Phoenix.LiveView
  def handle_info(:submissions_changed, socket), do: socket |> refresh() |> wrap(:noreply)

  @impl Phoenix.LiveView
  def handle_event("filter", %{"event_id" => event_id}, socket) do
    socket
    |> push_patch(to: queue_path(socket.assigns.status, known_event_id(socket, event_id)))
    |> wrap(:noreply)
  end

  def handle_event("select", %{"id" => id}, socket) do
    socket
    |> select(Enum.find(socket.assigns.submissions, &(&1.id == id)))
    |> wrap(:noreply)
  end

  def handle_event("assign", %{"review" => params}, socket) do
    socket |> assign_review(params) |> wrap(:noreply)
  end

  def handle_event("approve", %{"review" => params}, %{assigns: %{selected: %{}}} = socket) do
    params =
      params
      |> Map.take(~w(team_id requirement_id quantity))
      |> Map.reject(fn {_key, value} -> value == "" end)

    socket.assigns.selected
    |> Bingo.approve_submission(params, actor: socket.assigns.current_user)
    |> decided(
      socket,
      dgettext("submissions", "Approved."),
      dgettext("submissions", "Pick the team and the goal it counts towards first.")
    )
  end

  def handle_event("unapprove", _params, %{assigns: %{selected: %{}}} = socket) do
    socket.assigns.selected
    |> Bingo.unapprove_submission(actor: socket.assigns.current_user)
    |> decided(
      socket,
      dgettext("submissions", "No longer approved. It is back in the queue."),
      dgettext("submissions", "That could not be saved.")
    )
  end

  def handle_event("reject", _params, %{assigns: %{selected: %{}}} = socket) do
    socket.assigns.selected
    |> Bingo.reject_submission(actor: socket.assigns.current_user)
    |> decided(
      socket,
      dgettext("submissions", "Rejected."),
      dgettext("submissions", "That could not be saved.")
    )
  end

  def handle_event(event, _params, socket) when event in ["approve", "unapprove", "reject"] do
    wrap(socket, :noreply)
  end

  defp decided({:ok, _submission}, socket, message, _error) do
    socket |> refresh() |> put_flash(:info, message) |> wrap(:noreply)
  end

  defp decided({:error, _reason}, socket, _message, error) do
    socket |> put_flash(:error, error) |> wrap(:noreply)
  end

  # Keeps the selection where it is while it is still listed, and otherwise lands
  # on whatever took its place. What an admin has filled in but not saved survives
  # a refresh caused by somebody else's submission.
  defp refresh(socket) do
    %{selected: selected, submissions: previous} = socket.assigns

    submissions =
      Bingo.list_submissions!(
        %{status: socket.assigns.status, event_id: socket.assigns.event_id},
        load: @loads,
        actor: socket.assigns.current_user
      )

    socket = assign(socket, :submissions, submissions)
    kept = selected && Enum.find(submissions, &(&1.id == selected.id))

    if kept && kept.updated_at == selected.updated_at do
      assign_review(socket, socket.assigns.review.params)
    else
      index = Enum.find_index(previous, &(selected && &1.id == selected.id)) || 0
      select(socket, kept || Enum.at(submissions, index) || List.last(submissions))
    end
  end

  defp select(socket, nil), do: assign(socket, selected: nil, review: nil)

  defp select(socket, submission) do
    opts = [actor: socket.assigns.current_user]
    # A player put on a team after submitting: offer the one they are on now.
    team_id = submission.team_id || submission.participant.team_id

    board =
      Bingo.board_for_event!(
        submission.event_id,
        [load: [tiles: [requirements: [:item]]]] ++ opts
      )

    socket
    |> assign(:selected, submission)
    |> assign(:teams, Bingo.list_teams_for_event!(submission.event_id, opts))
    |> assign(:goals, goal_options(board))
    |> assign_review(%{
      "team_id" => to_string(team_id),
      "requirement_id" => submission.requirement_id || "",
      "quantity" => to_string(submission.quantity)
    })
  end

  defp assign_review(socket, params) do
    duplicates =
      Bingo.possible_duplicates(
        socket.assigns.selected,
        integer(params["team_id"]),
        uuid(params["requirement_id"]),
        load: [:team, participant: [:accounts]],
        actor: socket.assigns.current_user
      )

    assign(socket, review: to_form(params, as: :review), duplicates: duplicates)
  end

  defp goal_options(nil), do: []

  defp goal_options(board) do
    for tile <- board.tiles,
        goals = Enum.filter(tile.requirements, &(&1.kind == :item)),
        goals != [] do
      {tile.name || dgettext("submissions", "Untitled tile"),
       goals |> RequirementTree.sort() |> Enum.map(&{goal_label(&1), &1.id})}
    end
  end

  defp goal_label(%{quantity: 1, item: item}), do: item_label(item)
  defp goal_label(%{quantity: quantity, item: item}), do: "#{item_label(item)} × #{quantity}"

  defp item_label(%{variant: nil, name: name}), do: name
  defp item_label(%{variant: variant, name: name}), do: "#{name} (#{variant})"

  defp known_event_id(socket, id) do
    if Enum.any?(socket.assigns.events, &(&1.id == id)), do: id
  end

  defp queue_path(status, nil), do: ~p"/app/submissions?#{[status: status]}"

  defp queue_path(status, event_id),
    do: ~p"/app/submissions?#{[status: status, event_id: event_id]}"

  defp integer(value) do
    case Integer.parse(value || "") do
      {number, ""} -> number
      _other -> nil
    end
  end

  defp uuid(value) do
    case Ecto.UUID.cast(value) do
      {:ok, id} -> id
      :error -> nil
    end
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
          <form id="event-filter" phx-change="filter">
            <select
              name="event_id"
              class="select select-sm select-bordered"
              aria-label={dgettext("submissions", "Event")}
            >
              {Phoenix.HTML.Form.options_for_select(
                [{dgettext("submissions", "All events"), ""} | Enum.map(@events, &{&1.name, &1.id})],
                @event_id
              )}
            </select>
          </form>
        </:actions>
      </.header>

      <div role="tablist" class="tabs tabs-border">
        <.link
          :for={{status, label} <- status_tabs()}
          role="tab"
          id={"tab-#{status}"}
          patch={queue_path(status, @event_id)}
          class={["tab", @status == status && "tab-active"]}
        >
          {label}
        </.link>
      </div>

      <.empty_state
        :if={is_nil(@selected)}
        title={dgettext("submissions", "Nothing here")}
        icon="hero-check-circle"
      >
        {dgettext(
          "submissions",
          "New submissions show up here as soon as a player posts one in Discord."
        )}
      </.empty_state>

      <div class={["grid items-start gap-6 lg:grid-cols-5", is_nil(@selected) && "hidden"]}>
        <%!-- Not a stream: the rows show dates, which have to be rendered again when
        the browser's timezone arrives, and streamed rows would not be. --%>
        <div
          id="queue"
          class="max-h-[75vh] divide-y divide-base-200 overflow-y-auto rounded-box border border-base-300 lg:col-span-2"
        >
          <button
            :for={submission <- @submissions}
            id={"queue-#{submission.id}"}
            type="button"
            phx-click="select"
            phx-value-id={submission.id}
            class={[
              "flex w-full flex-col gap-1 px-4 py-3 text-left hover:bg-base-200",
              @selected && @selected.id == submission.id && "bg-base-200"
            ]}
          >
            <span class="font-medium">{player(submission.participant)}</span>
            <span class="text-xs text-base-content/60">
              {team_name(submission.team)}
              <span :if={submission.requirement}>
                &middot; {goal_label(submission.requirement)}
              </span>
            </span>
            <span class="text-xs text-base-content/50">
              {submission.event.name} &middot; {format_datetime(submission.submitted_at, @timezone)}
            </span>
          </button>
        </div>

        <div :if={@selected} id="submission" class="lg:col-span-3">
          <div class="card border border-base-300 bg-base-100">
            <div class="card-body gap-5">
              <div class="flex items-start justify-between gap-4">
                <div class="space-y-1">
                  <h2 class="card-title text-base">{player(@selected.participant)}</h2>
                  <p class="text-sm text-base-content/60">{@selected.event.name}</p>
                </div>
                <span class={["badge badge-sm", badge_class(@selected.status)]}>
                  {status_label(@selected.status)}
                </span>
              </div>

              <a
                href={~p"/app/submissions/#{@selected.id}/screenshot"}
                target="_blank"
                class="flex justify-center overflow-hidden rounded-box border border-base-300 bg-base-200/50"
              >
                <img
                  id={"screenshot-#{@selected.id}"}
                  src={~p"/app/submissions/#{@selected.id}/screenshot"}
                  alt={dgettext("submissions", "Submitted screenshot")}
                  class="max-h-[50vh] object-contain"
                />
              </a>

              <blockquote :if={@selected.note} class="border-l-4 border-base-300 pl-3 text-sm">
                {@selected.note}
              </blockquote>

              <div :if={@duplicates != []} id="duplicates" class="alert alert-warning items-start">
                <.icon name="hero-document-duplicate" class="size-5" />
                <div class="space-y-1 text-sm">
                  <p :for={other <- @duplicates}>
                    {duplicate_message(@selected, other)}
                    <span class="opacity-70">
                      {player(other.participant)}, {format_datetime(other.submitted_at, @timezone)}
                    </span>
                  </p>
                </div>
              </div>

              <.list>
                <:item title={dgettext("submissions", "Submitted")}>
                  {format_datetime(@selected.submitted_at, @timezone)}
                  <span :if={late?(@selected)} class="badge badge-warning badge-sm">
                    {dgettext("submissions", "After the event ended")}
                  </span>
                </:item>
                <:item
                  :if={@selected.participant.accounts != []}
                  title={dgettext("submissions", "Accounts")}
                >
                  {Enum.map_join(@selected.participant.accounts, ", ", & &1.display_name)}
                </:item>
                <:item :if={@selected.sent_by_name} title={dgettext("submissions", "Sent by")}>
                  {@selected.sent_by_name}
                </:item>
                <:item :if={@selected.reviewed_by} title={dgettext("submissions", "Last reviewed by")}>
                  {@selected.reviewed_by.username}
                </:item>
              </.list>

              <.form for={@review} id="review" phx-change="assign" phx-submit="approve">
                <div class="grid gap-x-4 sm:grid-cols-2">
                  <.input
                    field={@review[:team_id]}
                    type="select"
                    label={dgettext("bingo", "Team")}
                    prompt={dgettext("submissions", "Pick a team")}
                    options={Enum.map(@teams, &{&1.team_name, &1.id})}
                    required
                  />
                  <.input
                    field={@review[:quantity]}
                    type="number"
                    min="1"
                    label={dgettext("submissions", "Quantity")}
                    required
                  />
                </div>
                <.input
                  field={@review[:requirement_id]}
                  type="select"
                  label={dgettext("submissions", "Counts towards")}
                  prompt={dgettext("submissions", "Pick a goal")}
                  options={@goals}
                  required
                />
                <p :if={@goals == []} class="text-sm text-warning">
                  {dgettext("submissions", "The board of this event has no item goals yet.")}
                </p>

                <div class="card-actions mt-4 justify-end">
                  <button
                    :if={@selected.status != :rejected}
                    type="button"
                    id="reject"
                    phx-click="reject"
                    class="btn btn-ghost"
                  >
                    <.icon name="hero-x-mark" class="size-4" /> {dgettext("submissions", "Reject")}
                  </button>
                  <button
                    :if={@selected.status == :approved}
                    type="button"
                    id="unapprove"
                    phx-click="unapprove"
                    class="btn"
                  >
                    <.icon name="hero-arrow-uturn-left" class="size-4" />
                    {dgettext("submissions", "Un-approve")}
                  </button>
                  <.button variant="primary">
                    <.icon name="hero-check" class="size-4" />
                    {if(@selected.status == :approved,
                      do: dgettext("submissions", "Save changes"),
                      else: dgettext("submissions", "Approve")
                    )}
                  </.button>
                </div>
              </.form>
            </div>
          </div>
        </div>
      </div>
    </Layouts.Admin.shell>
    """
  end

  defp status_tabs, do: Enum.map([:pending, :approved, :rejected], &{&1, status_label(&1)})

  defp status_label(:pending), do: dgettext("submissions", "Pending")
  defp status_label(:approved), do: dgettext("submissions", "Approved")
  defp status_label(:rejected), do: dgettext("submissions", "Rejected")

  defp badge_class(:pending), do: "badge-warning"
  defp badge_class(:approved), do: "badge-success"
  defp badge_class(:rejected), do: "badge-ghost"

  # Backfilled participants have no Discord name, only accounts.
  defp player(%{discord_username: name}) when is_binary(name), do: name
  defp player(%{accounts: [account | _rest]}), do: account.display_name
  defp player(_unnamed), do: dgettext("submissions", "Unknown player")

  defp team_name(nil), do: dgettext("submissions", "No team")
  defp team_name(team), do: team.team_name

  defp duplicate_message(%{screenshot_sha256: hash}, %{screenshot_sha256: hash}) do
    dgettext("submissions", "The same image was already submitted.")
  end

  defp duplicate_message(_selected, _other) do
    dgettext("submissions", "This team already has one approved for this goal.")
  end

  defp late?(%{event: %{ends_at: nil}}), do: false

  defp late?(%{event: event} = submission),
    do: DateTime.after?(submission.submitted_at, event.ends_at)
end
