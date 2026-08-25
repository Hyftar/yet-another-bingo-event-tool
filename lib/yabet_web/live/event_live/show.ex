defmodule YabetWeb.EventLive.Show do
  @moduledoc """
  Everything about one event: the board, the teams, the settings and the status.

  This is where an event is built and then run from. It is deliberately one page
  with tabs rather than several routes, because managing an event means moving
  between the board and the teams constantly.
  """

  use YabetWeb, :live_view

  alias YabetWeb.PlaceholderData

  @impl Phoenix.LiveView
  def mount(%{"id" => id}, _session, socket) do
    # TODO: replace with `Yabet.Bingo.get_event!(id, load: [:board, :teams], actor: ...)`
    # and let the not-found case come out of Ash's error handling instead of a nil
    # check. A 404 here should render the error page, not a flash.
    case PlaceholderData.event(id) do
      nil ->
        socket
        |> put_flash(:error, dgettext("events", "That event does not exist."))
        |> push_navigate(to: ~p"/app")
        |> wrap(:ok)

      event ->
        socket
        |> assign(:page_title, event.name)
        |> assign(:event, event)
        |> assign(:tab, :board)
        |> wrap(:ok)
    end
  end

  @impl Phoenix.LiveView
  def handle_event("select-tab", %{"tab" => tab}, socket) do
    socket
    |> assign(tab: String.to_existing_atom(tab))
    |> wrap(:noreply)
  end

  # TODO: each of these maps onto an Ash action on `Yabet.Bingo.Event`:
  # `open_registration`, `start`, `finish`. Guard them with a state machine so an
  # event cannot go from :draft straight to :finished.
  def handle_event("transition", %{"to" => _to}, socket) do
    socket
    |> put_flash(
      :error,
      dgettext("events", "Changing event status is not implemented yet.")
    )
    |> wrap(:noreply)
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <Layouts.admin flash={@flash} current_user={@current_user} active={:events}>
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
            {format_range(@event.starts_at, @event.ends_at)} &middot; {@event.discord_guild}
          </:subtitle>
          <:actions>
            <%!-- TODO: show only the transitions the current status allows. --%>
            <.button phx-click="transition" phx-value-to="open">
              {dgettext("events", "Open registration")}
            </.button>
            <.button variant="primary" phx-click="transition" phx-value-to="start">
              {dgettext("events", "Start event")}
            </.button>
          </:actions>
        </.header>
      </div>

      <div class="grid gap-4 sm:grid-cols-4">
        <.summary_tile label={dgettext("bingo", "Teams")} value={@event.teams} />
        <.summary_tile label={dgettext("bingo", "Players")} value={@event.players} />
        <.summary_tile
          label={dgettext("events", "Tiles done")}
          value={"#{@event.tiles_completed}/#{@event.tiles_total}"}
        />
        <.summary_tile
          label={dgettext("events", "Awaiting review")}
          value={@event.pending_submissions}
          emphasis={@event.pending_submissions > 0}
        />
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

        <.not_built_yet
          title={dgettext("events", "Discord")}
          note={
            dgettext(
              "events",
              "Which server the event runs in, which channel submissions are posted to, and the webhook the daily summary is delivered through."
            )
          }
        />

        <%!--
        TODO: build this out. The attributes already exist on `Yabet.Bingo.Event`
        and the bot reads them; there is just no form yet:
          - name, description and dates, editable while the event is a draft
          - `discord_guild_id`, which is how a slash command finds its event, and
            `discord_channel_id`, where the registration announcement is posted
          - `registration_closes_at` and `prize_pool`, both shown in that announcement
          - the summary webhook, still per team on `Yabet.Bingo.Team`
          - a button for the `:open_registration` action, which is what actually
            posts the announcement
          - a destructive section: cancel the event, delete the board

        Organiser permissions are deliberately not here: `Yabet.Discord.Permissions`
        reads Manage Guild off the invoking member, so there is nothing to configure.
        --%>
      </div>
    </Layouts.admin>
    """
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
