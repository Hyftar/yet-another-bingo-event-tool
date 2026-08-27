defmodule YabetWeb.EventLive.Show do
  @moduledoc """
  Everything about one event: the board, the teams, the settings and the status.

  This is where an event is built and then run from. It is deliberately one page
  with tabs rather than several routes, because managing an event means moving
  between the board and the teams constantly.
  """

  use YabetWeb, :live_view

  alias Yabet.Bingo
  alias Yabet.Workers.AnnounceRegistrationWorker

  # `registration_open?` is what decides whether the bot still accepts `/register`,
  # so the page shows the same answer the bot would give rather than re-deriving
  # it from the status and the closing date.
  @loads [:team_count, :participant_count, :registration_open?]

  @impl Phoenix.LiveView
  def mount(%{"id" => id}, _session, socket) do
    # TODO: a missing event should render the 404 page rather than bouncing to the
    # dashboard with a flash. That needs an `Ash.Error` handler on the endpoint.
    case fetch_event(id, socket) do
      {:ok, event} ->
        socket
        |> assign(:page_title, event.name)
        |> assign(:tab, :board)
        |> assign_event(event)
        |> wrap(:ok)

      :error ->
        socket
        |> put_flash(:error, dgettext("events", "That event does not exist."))
        |> push_navigate(to: ~p"/app")
        |> wrap(:ok)
    end
  end

  @impl Phoenix.LiveView
  def handle_event("select-tab", %{"tab" => tab}, socket) do
    socket
    |> assign(tab: String.to_existing_atom(tab))
    |> wrap(:noreply)
  end

  def handle_event("open-registration", _params, socket) do
    case Bingo.open_registration(socket.assigns.event, actor: socket.assigns.current_user) do
      {:ok, event} ->
        socket
        |> assign_event(event)
        |> put_flash(:info, opened_message(event))
        |> wrap(:noreply)

      {:error, _reason} ->
        socket
        |> put_flash(:error, dgettext("events", "Could not open registration."))
        |> wrap(:noreply)
    end
  end

  # Separate from opening registration, because the announcement carries the dates
  # and the pot: those change, and re-posting them should not mean changing the
  # event's status to do it.
  def handle_event("announce", _params, socket) do
    case AnnounceRegistrationWorker.enqueue(socket.assigns.event) do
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

  def handle_event("validate-discord", %{"form" => params}, socket) do
    socket
    |> assign(:discord_form, AshPhoenix.Form.validate(socket.assigns.discord_form, scrub(params)))
    |> wrap(:noreply)
  end

  def handle_event("save-discord", %{"form" => params}, socket) do
    case AshPhoenix.Form.submit(socket.assigns.discord_form, params: scrub(params)) do
      {:ok, event} ->
        socket
        |> assign_event(reload(event, socket))
        |> put_flash(:info, dgettext("events", "Discord settings saved."))
        |> wrap(:noreply)

      {:error, form} ->
        socket
        |> assign(:discord_form, form)
        |> wrap(:noreply)
    end
  end

  # TODO: `:start` and `:finish` actions on `Yabet.Bingo.Event`, guarded by a state
  # machine so an event cannot go from :draft straight to :finished.
  def handle_event("transition", %{"to" => _to}, socket) do
    socket
    |> put_flash(
      :error,
      dgettext("events", "Changing event status is not implemented yet.")
    )
    |> wrap(:noreply)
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
      _not_found -> :error
    end
  end

  defp assign_event(socket, event) do
    socket
    |> assign(:event, event)
    |> assign_discord_form(event)
  end

  defp assign_discord_form(socket, event) do
    form =
      event
      |> AshPhoenix.Form.for_update(:update_discord_settings, actor: socket.assigns.current_user)
      |> to_form()

    assign(socket, :discord_form, form)
  end

  # `AshPhoenix.Form.submit/2` hands back the updated record without the
  # aggregates the page renders, so they are asked for again.
  defp reload(event, socket) do
    Ash.load!(event, @loads, actor: socket.assigns.current_user)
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

  # Form params arrive as strings, and two of them need help before Ash sees them:
  # a cleared field is `""` rather than absent, which is not the same as `nil` to
  # an integer or a datetime; and `datetime-local` inputs leave the seconds off,
  # which stops the timestamp parsing at all.
  defp scrub(params) do
    Map.new(params, fn
      {key, ""} -> {key, nil}
      {"registration_closes_at", value} -> {"registration_closes_at", with_seconds(value)}
      {key, value} -> {key, value}
    end)
  end

  defp with_seconds(value) when is_binary(value) do
    if Regex.match?(~r/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/, value), do: value <> ":00", else: value
  end

  defp with_seconds(value), do: value

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <Layouts.Admin.shell flash={@flash} current_user={@current_user} active={:events}>
      <div class="space-y-2">
        <.link navigate={~p"/app"} class="inline-flex items-center gap-1 text-sm link link-hover">
          <.icon name="hero-arrow-left" class="size-4" /> {dgettext("events", "Dashboard")}
        </.link>

        <.header>
          <span class="flex items-center gap-3">
            {@event.name}
            <.status_badge status={@event.status} />
          </span>
          <:subtitle>
            {format_range(@event.starts_at, @event.ends_at, @timezone)}
          </:subtitle>
          <:actions>
            <.button
              :if={@event.status == :draft}
              variant="primary"
              phx-click="open-registration"
            >
              {dgettext("events", "Open registration")}
            </.button>
            <%!-- Available for a running event too: the announcement carries the
            dates and the pot, which are worth re-posting when they change or when
            latecomers ask. --%>
            <.button
              :if={@event.status in [:open, :running]}
              phx-click="announce"
              disabled={blank?(@event.discord_channel_id)}
            >
              {dgettext("events", "Post announcement")}
            </.button>
            <.button
              :if={@event.status == :open}
              variant="primary"
              phx-click="transition"
              phx-value-to="start"
            >
              {dgettext("events", "Start event")}
            </.button>
            <.button :if={@event.status == :running} phx-click="transition" phx-value-to="finish">
              {dgettext("events", "Finish event")}
            </.button>
          </:actions>
        </.header>
      </div>

      <%!-- Without a channel the announcement job has nowhere to post and cancels
      itself, so say that here rather than letting it fail quietly in the queue. --%>
      <div
        :if={@event.status != :draft and blank?(@event.discord_channel_id)}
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

      <div class="grid gap-4 sm:grid-cols-4">
        <.summary_tile label={dgettext("bingo", "Teams")} value={@event.team_count} />
        <.summary_tile label={dgettext("bingo", "Players")} value={@event.participant_count} />
        <%!-- Both of these wait on `Yabet.Bingo.Tile` and `Yabet.Bingo.Submission`.
        A dash says "no such thing yet"; a zero would claim there is a board and
        nothing done on it. --%>
        <.summary_tile label={dgettext("events", "Tiles done")} value="--" />
        <.summary_tile label={dgettext("events", "Awaiting review")} value="--" />
      </div>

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

      <div :if={@tab == :board} class="space-y-4">
        <%!-- The board editor is the biggest piece of unwritten work in the app. --%>
        <.not_built_yet
          title={dgettext("events", "Board editor")}
          note={
            dgettext(
              "events",
              "A grid of tiles, each with a name, a requirement, points and a position. Tiles come in two kinds: ones a player evidences with a screenshot, and ones resolved automatically from a Wise Old Man metric crossing a threshold."
            )
          }
        />

        <%!--
        TODO: build this out:
          - a drag-and-drop grid sized from the board (5x5, 7x7, ...)
          - per-tile form: name, requirement, points, screenshot-required flag
          - for metric tiles, a metric picker fed by `Yabet.BingoTools.MetricSummarizer`
          - a preview of what the bot renders into Discord
          - import and export, so a board can be reused across events
        --%>
        <.not_built_yet
          title={dgettext("events", "Board preview")}
          note={
            dgettext(
              "events",
              "The rendered image the Discord bot posts, so the layout can be checked before the event opens."
            )
          }
        />
      </div>

      <div :if={@tab == :teams} class="space-y-4">
        <.not_built_yet
          title={dgettext("events", "Teams and rosters")}
          note={
            dgettext(
              "events",
              "Teams exist as Ecto schemas already (Yabet.Schemas.Team and Yabet.Schemas.Player); this tab is where they get names, colours, a Discord webhook and their roster."
            )
          }
        />

        <%!--
        TODO: build this out:
          - create, rename and delete teams; each has a Discord webhook already
          - move a player between teams without losing their submissions
          - balance helper: show each team's combined WOM stats
          - a per-team standings table, which doubles as the public leaderboard
        --%>
      </div>

      <div :if={@tab == :submissions} class="space-y-4">
        <.not_built_yet
          title={dgettext("events", "Submissions for this event")}
          note={
            dgettext(
              "events",
              "The same queue as the review page, scoped to this event and including decisions that have already been made."
            )
          }
        />

        <.button navigate={~p"/app/submissions"}>
          {dgettext("events", "Open the full review queue")}
        </.button>
      </div>

      <div :if={@tab == :settings} class="space-y-4">
        <div class="card border border-base-300 bg-base-100">
          <div class="card-body gap-4">
            <h3 class="card-title text-base">{dgettext("events", "Wise Old Man")}</h3>
            <p class="text-sm text-base-content/70">
              {dgettext(
                "events",
                "Metric tiles resolve from a WOM competition created for the event. %{worker} keeps its participant list in sync.",
                worker: "Yabet.Workers.UpdateCompetitionWorker"
              )}
            </p>
            <.list>
              <:item title={dgettext("events", "Competition")}>
                {@event.wom_competition_id || dgettext("events", "Not created yet")}
              </:item>
            </.list>
            <%!-- TODO: a button that creates the WOM competition through
            `Yabet.WOM.Competitions` and stores the returned id and verification
            code on the event. --%>
          </div>
        </div>

        <div class="card border border-base-300 bg-base-100">
          <div class="card-body gap-4">
            <h3 class="card-title text-base">{dgettext("events", "Discord")}</h3>
            <p class="text-sm text-base-content/70">
              {dgettext(
                "events",
                "The server slash commands are answered in, and the channel the registration announcement is posted to. Both are snowflakes: turn on Developer Mode in Discord, then right click the server or channel and Copy ID."
              )}
            </p>

            <.form
              for={@discord_form}
              id="discord-settings"
              phx-change="validate-discord"
              phx-submit="save-discord"
            >
              <div class="grid gap-4 sm:grid-cols-2">
                <.input
                  field={@discord_form[:discord_guild_id]}
                  type="text"
                  label={dgettext("events", "Server ID")}
                />
                <.input
                  field={@discord_form[:discord_channel_id]}
                  type="text"
                  label={dgettext("events", "Announcement channel ID")}
                />
                <.input
                  field={@discord_form[:registration_closes_at]}
                  type="datetime-local"
                  label={dgettext("events", "Registration closes")}
                />
                <.input
                  field={@discord_form[:prize_pool]}
                  type="number"
                  min="0"
                  step="1"
                  label={dgettext("events", "Prize pool (gp)")}
                />
              </div>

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
          - name, description and dates, editable while the event is a draft
          - the summary webhook, still per team on `Yabet.Bingo.Team`
          - a destructive section: cancel the event, delete the board

        Organiser permissions are deliberately not here: `Yabet.Discord.Permissions`
        reads Manage Guild off the invoking member, so there is nothing to configure.
        --%>
      </div>
    </Layouts.Admin.shell>
    """
  end

  defp blank?(value), do: value in [nil, ""]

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
