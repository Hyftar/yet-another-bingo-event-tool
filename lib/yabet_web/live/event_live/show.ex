defmodule YabetWeb.EventLive.Show do
  @moduledoc """
  Everything about one event: the board, the teams, the settings and the status.

  This is where an event is built and then run from. It is deliberately one page
  with tabs rather than several routes, because managing an event means moving
  between the board and the teams constantly.
  """

  use YabetWeb, :live_view

  alias Yabet.Bingo
  alias Yabet.Bingo.RosterNotifier
  alias Yabet.Bingo.Scoreboard
  alias Yabet.Bingo.SubmissionNotifier
  alias Yabet.Workers.AnnounceRegistrationWorker

  import Yabet.Utils.Form

  alias YabetWeb.EventLive.BoardLayout
  alias YabetWeb.EventLive.Teams
  alias YabetWeb.EventParams

  # Long enough for a whole event being balanced to come in as one change.
  @roster_settles_after 200

  # `registration_open?` is what decides whether the bot still accepts `/register`,
  # so the page shows the same answer the bot would give rather than re-deriving
  # it from the status and the closing date.
  @loads [
    :phase,
    :team_count,
    :participant_count,
    :pending_submissions,
    :registration_open?,
    :wom_verification_code_saved?
  ]

  @impl Phoenix.LiveView
  def mount(%{"id" => id}, _session, socket) do
    if connected?(socket), do: SubmissionNotifier.subscribe()

    case fetch_event(id, socket) do
      {:ok, event} ->
        if connected?(socket), do: RosterNotifier.subscribe(event.id)

        socket
        |> assign(page_title: event.name)
        |> assign(tab: :board, team_id: nil, refused_resizes: 0, roster_timer: nil)
        |> assign_event(event)
        |> BoardLayout.attach()
        |> Teams.attach()
        |> assign_scoreboard()

      {:error, :not_found} ->
        socket
        |> put_flash(:error, dgettext("events", "That event does not exist."))
        |> push_navigate(to: ~p"/app")
    end
    |> wrap(:ok)
  end

  # Only the counts and the board. `assign_event/2` would rebuild the settings
  # form and throw away whatever is being typed into it.
  @impl Phoenix.LiveView
  def handle_info(:submissions_changed, socket) do
    socket
    |> assign(:event, reload(socket.assigns.event, socket))
    |> assign_scoreboard()
    |> wrap(:noreply)
  end

  def handle_info(:roster_changed, %{assigns: %{roster_timer: nil}} = socket) do
    timer = Process.send_after(self(), :reload_roster, @roster_settles_after)
    socket |> assign(:roster_timer, timer) |> wrap(:noreply)
  end

  def handle_info(:roster_changed, socket), do: wrap(socket, :noreply)

  def handle_info(:reload_roster, socket) do
    socket
    |> assign(:roster_timer, nil)
    |> assign(:event, reload(socket.assigns.event, socket))
    |> assign_scoreboard()
    |> Teams.load()
    |> wrap(:noreply)
  end

  @impl Phoenix.LiveView
  def handle_event("select-tab", %{"tab" => tab}, socket) do
    socket
    |> assign(tab: String.to_existing_atom(tab))
    |> Teams.load()
    |> wrap(:noreply)
  end

  def handle_event("create-board", %{"size" => size}, socket) do
    %{event_id: socket.assigns.event.id, size: size}
    |> Bingo.create_board(actor: socket.assigns.current_user)
    |> board_changed(socket, dgettext("board", "Could not create the board."))
  end

  def handle_event("resize-board", %{"size" => size}, socket) do
    socket.assigns.scoreboard.board
    |> Bingo.resize_board(size, actor: socket.assigns.current_user)
    |> board_changed(
      socket,
      dgettext(
        "board",
        "Some tiles that would no longer fit have something on them. Clear those first."
      )
    )
  end

  def handle_event("view-team", %{"team_id" => team_id}, socket) do
    team = Enum.find(socket.assigns.scoreboard.teams, &(to_string(&1.id) == team_id))
    socket |> assign(:team_id, team && team.id) |> wrap(:noreply)
  end

  def handle_event("open-registration", _params, socket) do
    case Bingo.open_registration(socket.assigns.event, actor: socket.assigns.current_user) do
      {:ok, event} ->
        socket
        |> assign(:event, reload(event, socket))
        |> put_flash(:info, opened_message(event))
        |> wrap(:noreply)

      {:error, _reason} ->
        socket
        |> assign(:event, reload(socket.assigns.event, socket))
        |> put_flash(:error, dgettext("events", "Could not open registration."))
        |> wrap(:noreply)
    end
  end

  # Read again first: the page may have been open since before the event ended.
  def handle_event("announce", _params, socket) do
    socket = assign(socket, :event, reload(socket.assigns.event, socket))
    announce(socket.assigns.event, socket)
  end

  def handle_event("validate-event", %{"form" => params}, socket) do
    socket
    |> assign(
      :event_form,
      AshPhoenix.Form.validate(
        socket.assigns.event_form,
        EventParams.clean(params, socket.assigns.timezone)
      )
    )
    |> wrap(:noreply)
  end

  def handle_event("save-event", %{"form" => params}, socket) do
    case AshPhoenix.Form.submit(socket.assigns.event_form,
           params: EventParams.clean(params, socket.assigns.timezone)
         ) do
      {:ok, event} ->
        socket
        |> assign_event(reload(event, socket))
        |> put_flash(:info, dgettext("events", "Event settings saved."))
        |> wrap(:noreply)

      {:error, form} ->
        socket
        |> assign(:event_form, form)
        |> wrap(:noreply)
    end
  end

  def handle_event("finish-event", _params, socket) do
    case Bingo.finish_event(socket.assigns.event, actor: socket.assigns.current_user) do
      {:ok, event} ->
        socket
        |> assign(:event, reload(event, socket))
        |> put_flash(:info, dgettext("events", "The event is finished."))
        |> wrap(:noreply)

      # Usually because it is over already, which reloading then shows.
      {:error, _reason} ->
        socket
        |> assign(:event, reload(socket.assigns.event, socket))
        |> put_flash(:error, dgettext("events", "Only an event that is running can be finished."))
        |> wrap(:noreply)
    end
  end

  # Read again first, since what brings an event back depends on how it ended.
  def handle_event("reopen-event", _params, socket) do
    socket = assign(socket, :event, reload(socket.assigns.event, socket))
    result = Bingo.reopen_event(socket.assigns.event, actor: socket.assigns.current_user)

    result
    |> reopened(assign(socket, :event, reload(socket.assigns.event, socket)))
    |> wrap(:noreply)
  end

  def handle_event("return-to-draft", _params, socket) do
    result = Bingo.return_event_to_draft(socket.assigns.event, actor: socket.assigns.current_user)
    socket = assign(socket, :event, reload(socket.assigns.event, socket))

    case result do
      {:ok, _event} ->
        put_flash(
          socket,
          :info,
          dgettext(
            "events",
            "Registration is closed and the event is a draft again. Players who registered are still in."
          )
        )

      {:error, _reason} ->
        put_flash(
          socket,
          :error,
          dgettext("events", "Only an event that has not started can go back to draft.")
        )
    end
    |> wrap(:noreply)
  end

  defp reopened({:ok, _event}, socket) do
    put_flash(socket, :info, dgettext("events", "The event is open again."))
  end

  defp reopened({:error, _reason}, %{assigns: %{event: %{phase: :finished} = event}} = socket) do
    socket |> assign(:tab, :settings) |> put_flash(:info, needs_time_message(event))
  end

  # Somebody else brought it back in the meantime, which the page now shows.
  defp reopened({:error, _reason}, socket) do
    put_flash(socket, :error, dgettext("events", "This event is not finished anymore."))
  end

  defp needs_time_message(%{status: :finished}) do
    dgettext("events", "Its end date has passed. Set a later one here, then reopen the event.")
  end

  # Never finished by hand, so the date is all that ended it.
  defp needs_time_message(_event) do
    dgettext("events", "Its end date has passed. Set a later one here to bring the event back.")
  end

  defp announce(%{phase: :draft}, socket) do
    socket
    |> put_flash(
      :error,
      dgettext("events", "Registration is not open, so there is nothing to announce.")
    )
    |> wrap(:noreply)
  end

  defp announce(%{phase: :finished}, socket) do
    socket
    |> put_flash(
      :error,
      dgettext("events", "This event is over, so there is nothing to announce.")
    )
    |> wrap(:noreply)
  end

  defp announce(event, socket) do
    case AnnounceRegistrationWorker.enqueue(event) do
      {:ok, _job} ->
        socket
        |> put_flash(:info, dgettext("events", "The announcement is on its way to Discord."))
        |> wrap(:noreply)

      {:error, _reason} ->
        socket
        |> put_flash(:error, dgettext("events", "Could not queue the announcement."))
        |> wrap(:noreply)
    end
  end

  # A refused size is still what the browser's picker shows, and LiveView leaves a
  # focused select alone. Counting refusals gives it a new id, so it is replaced.
  defp board_changed(result, socket, error) do
    socket = assign_scoreboard(socket)

    case result do
      {:ok, _board} ->
        socket

      {:error, _reason} ->
        socket |> update(:refused_resizes, &(&1 + 1)) |> put_flash(:error, error)
    end
    |> wrap(:noreply)
  end

  defp assign_scoreboard(socket) do
    assign(
      socket,
      :scoreboard,
      Scoreboard.build(socket.assigns.event.id, actor: socket.assigns.current_user)
    )
  end

  defp fetch_event(id, socket) do
    # A path segment that is not a uuid never reaches the database: Ash would
    # raise on the cast rather than come back empty, and "not an id" and "no such
    # id" are the same answer to whoever typed the URL.
    with {:ok, id} <- Ecto.UUID.cast(id),
         {:ok, event} <-
           Bingo.get_event(id, load: @loads, actor: socket.assigns.current_user) do
      {:ok, event}
    else
      _not_found -> {:error, :not_found}
    end
  end

  defp assign_event(socket, event) do
    socket
    |> assign(:event, event)
    |> then(fn socket ->
      event
      |> AshPhoenix.Form.for_update(:update_settings, actor: socket.assigns.current_user)
      |> to_form()
      |> then(&assign(socket, :event_form, &1))
    end)
  end

  # Read from scratch: `Ash.load!/2` would only add the calculations to the record
  # at hand, and leave its name, dates and ids as they were when it was read.
  defp reload(event, socket) do
    Bingo.get_event!(event.id, load: @loads, actor: socket.assigns.current_user)
  end

  defp opened_message(%{discord_channel_id: channel}) when channel in [nil, ""] do
    dgettext(
      "events",
      "Registration is open. Nothing was announced: this event has no Discord channel set."
    )
  end

  defp opened_message(_event) do
    dgettext("events", "Registration is open. The announcement is on its way to Discord.")
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <Layouts.Admin.shell flash={@flash} current_user={@current_user} active={:events}>
      <div class="-mt-4 space-y-3">
        <div>
          <.link navigate={~p"/app"} class="inline-flex items-center gap-1 text-sm link link-hover">
            <.icon name="hero-arrow-left" class="size-4" /> {dgettext("events", "Dashboard")}
          </.link>

          <.header>
            <span class="flex items-center gap-3">
              {@event.name}
              <.status_badge status={@event.phase} />
            </span>
            <:subtitle>
              {format_range(@event.starts_at, @event.ends_at, @timezone)}
            </:subtitle>
            <:actions>
              <div class="flex gap-2 max-sm:flex-col">
                <.link
                  :if={@event.status != :draft}
                  id="public-board"
                  href={~p"/boards/#{@event.id}"}
                  target="_blank"
                  class="btn btn-ghost"
                >
                  {dgettext("events", "Public board")}
                  <.icon name="hero-arrow-top-right-on-square" class="size-4" />
                </.link>
                <.button
                  :if={@event.phase == :draft}
                  variant="primary"
                  phx-click="open-registration"
                >
                  {dgettext("events", "Open registration")}
                </.button>
                <%!-- Available for a running event too: the announcement carries the
            dates and the pot, which are worth re-posting when they change or
                when latecomers ask. --%>
                <.button
                  :if={@event.phase in [:open, :running]}
                  phx-click="announce"
                  disabled={blank?(@event.discord_channel_id)}
                >
                  {dgettext("events", "Post announcement")}
                </.button>
                <.button
                  :if={@event.phase == :running}
                  id="finish-event"
                  phx-click="finish-event"
                  data-confirm={
                    dgettext(
                      "events",
                      "Finish this event now? Players can no longer submit drops until it is reopened."
                    )
                  }
                >
                  {dgettext("events", "Finish event")}
                </.button>
                <.button
                  :if={@event.phase == :open}
                  id="return-to-draft"
                  phx-click="return-to-draft"
                >
                  {dgettext("events", "Back to draft")}
                </.button>
                <.button
                  :if={@event.phase == :finished}
                  id="reopen-event"
                  phx-click="reopen-event"
                >
                  {dgettext("events", "Reopen event")}
                </.button>
              </div>
            </:actions>
          </.header>
        </div>

        <.no_channel_warning :if={not board_shown?(assigns)} event={@event} />

        <.summary
          :if={not board_shown?(assigns)}
          event={@event}
          scoreboard={@scoreboard}
        />

        <div role="tablist" class="tabs tabs-border">
          <button
            :for={{tab, label, icon} <- tabs()}
            type="button"
            role="tab"
            phx-click="select-tab"
            phx-value-tab={tab}
            class={["tab gap-2", @tab == tab && "tab-active"]}
          >
            <.icon name={icon} class="size-4" />
            {label}
          </button>
        </div>

        <.board_panel
          :if={@tab == :board}
          scoreboard={@scoreboard}
          team_id={@team_id}
          refused_resizes={@refused_resizes}
          arranging?={@arranging?}
          layout_undoable?={@layout_undo != []}
        >
          <.no_channel_warning event={@event} />
          <.counts event={@event} scoreboard={@scoreboard} />
        </.board_panel>

        <.teams_panel
          :if={@tab == :teams}
          event={@event}
          roster={@roster}
          balance={@balance}
          renaming={@renaming}
          undo={@teams_undo}
          settings_form={@team_form}
          timezone={@timezone}
        />

        <div :if={@tab == :submissions} class="space-y-4">
          <p class="text-sm text-base-content/70">
            {dgettext(
              "events",
              "Players send drops in with /submit. They count once an admin has said which goal they are for and approved them."
            )}
          </p>

          <.button navigate={~p"/app/submissions?#{[event_id: @event.id]}"}>
            {dgettext("events", "Open the review queue")}
          </.button>
        </div>

        <div :if={@tab == :settings} class="space-y-4">
          <div class="card border border-base-300 bg-base-100">
            <div class="card-body gap-4">
              <h3 class="card-title text-base">{dgettext("events", "Wise Old Man")}</h3>
              <p class="text-sm text-base-content/70">
                {dgettext(
                  "events",
                  "Metric tiles resolve from a WOM competition created for the event. A worker keeps the participant list in sync."
                )}
              </p>
              <.list>
                <:item title={dgettext("events", "Competition")}>
                  {@event.wom_competition_id || dgettext("events", "Not created yet")}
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
              <%!-- TODO: a button that creates the WOM competition through
            `Yabet.WOM.Competitions` and stores the returned id and verification
            code on the event. --%>
            </div>
          </div>

          <div class="card border border-base-300 bg-base-100">
            <div class="card-body gap-4">
              <h3 class="card-title text-base">{dgettext("events", "General settings")}</h3>
              <.form
                for={@event_form}
                id="event-settings"
                phx-change="validate-event"
                phx-submit="save-event"
              >
                <.event_fields
                  form={@event_form}
                  timezone={@timezone}
                  code_saved?={@event.wom_verification_code_saved?}
                />

                <div class="mt-4 flex items-center gap-3">
                  <.button variant="primary">{dgettext("events", "Save")}</.button>
                  <span :if={@event.registration_open?} class="text-sm text-base-content/60">
                    {dgettext("events", "The bot is accepting /register right now.")}
                  </span>
                </div>
              </.form>
            </div>
          </div>

          <%!--
        TODO: still to build here:
          - a description
          - the summary webhook, still per team on `Yabet.Bingo.Team`
          - a destructive section: cancel the event, delete the board

        Organiser permissions are deliberately not here: `Yabet.Discord.Permissions`
        reads Manage Guild off the invoking member, so there is nothing to configure.
        --%>
        </div>
      </div>
    </Layouts.Admin.shell>
    """
  end

  # The board needs the height, so on its tab whatever would sit above it goes
  # beside it instead.
  defp board_shown?(assigns), do: assigns.tab == :board and assigns.scoreboard != nil

  attr :event, :map, required: true

  # Without a channel the announcement job has nowhere to post and cancels itself,
  # so say that here rather than letting it fail quietly in the queue.
  defp no_channel_warning(assigns) do
    ~H"""
    <div
      :if={@event.phase in [:open, :running] and blank?(@event.discord_channel_id)}
      class="alert alert-warning"
    >
      <.icon name="hero-exclamation-triangle" class="size-5" />
      <span>
        {dgettext(
          "events",
          "No Discord channel is set, so nothing can be announced. Add one under Settings."
        )}
      </span>
    </div>
    """
  end

  attr :event, :map, required: true
  attr :scoreboard, :any, required: true

  defp summary(assigns) do
    ~H"""
    <div class="grid gap-4 sm:grid-cols-4">
      <.summary_tile label={dgettext("bingo", "Teams")} value={@event.team_count} />
      <.summary_tile label={dgettext("bingo", "Players")} value={@event.participant_count} />
      <.summary_tile
        label={dgettext("events", "Tiles done")}
        value={tiles_done(@scoreboard)}
        hint={dgettext("events", "Across all teams")}
      />
      <.summary_tile
        label={dgettext("events", "Awaiting review")}
        value={@event.pending_submissions}
        emphasis={@event.pending_submissions > 0}
      />
    </div>
    """
  end

  attr :event, :map, required: true
  attr :scoreboard, :any, required: true

  # `summary/1` for beside the board. The standings above it already have the teams.
  defp counts(assigns) do
    ~H"""
    <dl class="grid grid-cols-[1fr_auto] gap-x-4 gap-y-1 px-3 text-sm">
      <dt class="text-base-content/60">{dgettext("bingo", "Players")}</dt>
      <dd class="text-right tabular-nums">{@event.participant_count}</dd>
      <dt class="text-base-content/60">{dgettext("events", "Tiles done")}</dt>
      <dd class="text-right tabular-nums">{tiles_done(@scoreboard)}</dd>
      <dt class="text-base-content/60">{dgettext("events", "Awaiting review")}</dt>
      <dd class={[
        "text-right tabular-nums",
        @event.pending_submissions > 0 && "font-semibold text-warning"
      ]}>
        {@event.pending_submissions}
      </dd>
    </dl>
    """
  end

  # A dash says there is no board; a zero would claim one with nothing done on it.
  defp tiles_done(nil), do: "--"

  defp tiles_done(scoreboard) do
    scoreboard |> Scoreboard.standings() |> Enum.map(& &1.tiles) |> Enum.sum()
  end

  # Built per render rather than held in a module attribute so the labels follow
  # the current locale.
  defp tabs do
    [
      {:board, dgettext("events", "Board"), "hero-squares-2x2"},
      {:teams, dgettext("events", "Teams"), "hero-user-group"},
      {:submissions, dgettext("events", "Submissions"), "hero-inbox-stack"},
      {:settings, dgettext("events", "Settings"), "hero-cog-6-tooth"}
    ]
  end
end
