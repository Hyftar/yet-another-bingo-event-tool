defmodule YabetWeb.PublicBoardLive do
  @moduledoc """
  Every team's board of one event, for anybody with the link.

  There is no signing in and nothing to click. A board only shows once its event has
  started, so the tiles are not given away beforehand, and a draft does not exist as
  far as this page is concerned.

  Reads everything again once a minute instead of listening for changes: gains,
  approvals and edits all move a board, and a page left open by a whole clan should
  cost the same however busy the event is.
  """

  use YabetWeb, :live_view

  alias Yabet.Bingo
  alias Yabet.Bingo.Scoreboard

  @refresh_every :timer.minutes(1)

  @impl Phoenix.LiveView
  def mount(%{"id" => id}, _session, socket) do
    if connected?(socket), do: :timer.send_interval(@refresh_every, :refresh)

    socket |> assign(:event_id, id) |> load() |> wrap(:ok)
  end

  @impl Phoenix.LiveView
  def handle_info(:refresh, socket), do: socket |> load() |> wrap(:noreply)

  # The status, because a draft whose dates have gone by counts as finished.
  defp load(socket) do
    with {:ok, id} <- Ecto.UUID.cast(socket.assigns.event_id),
         {:ok, %{status: status} = event} when status != :draft <-
           Bingo.get_event(id, load: [:phase]) do
      assign(socket,
        page_title: event.name,
        event: event,
        scoreboard: if(event.phase in [:running, :finished], do: Scoreboard.build(event.id))
      )
    else
      _not_public ->
        socket
        |> assign(event: nil, scoreboard: nil)
        |> put_flash(:error, dgettext("boards", "There is no such board."))
        |> redirect(to: ~p"/")
    end
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <Layouts.Landing.shell flash={@flash}>
      <section :if={@event} class="mx-auto max-w-6xl space-y-6 px-4 py-8 sm:px-6 lg:px-8">
        <.header>
          <span class="flex flex-wrap items-center gap-3">
            {@event.name}
            <.status_badge status={@event.phase} />
          </span>
          <:subtitle>{format_range(@event.starts_at, @event.ends_at, @timezone)}</:subtitle>
        </.header>

        <.empty_state
          :if={is_nil(@scoreboard)}
          icon="hero-squares-2x2"
          title={waiting(@event)}
        />

        <div :if={@scoreboard} id="boards" class="flex flex-wrap gap-x-10 gap-y-8">
          <.slim_board :if={@scoreboard.teams == []} id="board" scoreboard={@scoreboard} />

          <article
            :for={standing <- Scoreboard.standings(@scoreboard)}
            :key={standing.team.id}
            id={"board-#{standing.team.id}"}
            class="w-min space-y-2"
          >
            <%!-- No width of its own, so a long name is cut off at the board's edge. --%>
            <header class="flex w-0 min-w-full items-baseline justify-between gap-3">
              <h2 class="min-w-0 truncate font-semibold" title={standing.team.team_name}>
                {standing.team.team_name}
              </h2>
              <span class="shrink-0 text-sm tabular-nums text-base-content/60">
                {standing.tiles}/{length(@scoreboard.board.tiles)}
              </span>
            </header>
            <.slim_board scoreboard={@scoreboard} team_id={standing.team.id} />
          </article>
        </div>
      </section>
    </Layouts.Landing.shell>
    """
  end

  defp waiting(%{phase: :open}) do
    dgettext("boards", "The board is revealed when the event starts.")
  end

  defp waiting(_event), do: dgettext("boards", "This event has no board yet.")
end
