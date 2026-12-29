defmodule YabetWeb.PublicBoardLive do
  @moduledoc """
  The board of one event, for anybody with the link, a tab per team.

  The team is in the URL, so that a link can lead to a particular one. There is no
  signing in and nothing to change. Picking a tile opens what it asks for and how the
  team is doing on it, all of which is on the scoreboard already. A board only shows
  once its event has started, so the tiles are not given away beforehand, and a draft
  does not exist as far as this page is concerned.

  Follows `Yabet.Bingo.BoardNotifier`. Changes come in bursts and a whole clan may have
  the page open, so it reads everything again at most once per `@settles_after`. An
  event starts and ends without anything being written, so there is a timer for that,
  which also picks up what was never announced; see `@longest_wait`.
  """

  use YabetWeb, :live_view

  alias Yabet.Bingo
  alias Yabet.Bingo.BoardNotifier
  alias Yabet.Bingo.Scoreboard

  @settles_after 500

  # The database decides whether an event has started, and its clock may be behind.
  @clock_margin :timer.seconds(1)

  # A change does not get here when it was made by the version a deploy is replacing,
  # since the two do not share their PubSub, nor when it was an import of items.
  @longest_wait :timer.minutes(5)

  @impl Phoenix.LiveView
  def mount(%{"id" => id}, _session, socket) do
    if connected?(socket), do: BoardNotifier.subscribe()

    socket
    |> assign(event_id: id, team_param: nil, team_id: nil, tile_id: nil)
    |> assign(reload_timer: nil, catch_up_timer: nil)
    |> load()
    |> wrap(:ok)
  end

  @impl Phoenix.LiveView
  def handle_params(params, _uri, socket) do
    socket
    |> assign(team_param: params["team"], team_id: nil)
    |> assign_team()
    |> wrap(:noreply)
  end

  @impl Phoenix.LiveView
  def handle_info({:board_changed, subject}, %{assigns: %{reload_timer: nil}} = socket) do
    if BoardNotifier.concerns?(subject, socket.assigns.event_id, socket.assigns.scoreboard) do
      assign(socket, :reload_timer, Process.send_after(self(), :reload, @settles_after))
    else
      socket
    end
    |> wrap(:noreply)
  end

  def handle_info({:board_changed, _subject}, socket), do: wrap(socket, :noreply)

  def handle_info(:reload, socket) do
    socket |> assign(:reload_timer, nil) |> load() |> wrap(:noreply)
  end

  def handle_info(:catch_up, socket), do: socket |> load() |> wrap(:noreply)

  # What is sent is only looked up on the scoreboard, never in the database, and what
  # is not on it does not open.
  @impl Phoenix.LiveView
  def handle_event("open-tile", %{"tile" => tile_id}, socket) do
    socket |> assign(:tile_id, tile_id) |> wrap(:noreply)
  end

  def handle_event("close-tile", _params, socket) do
    socket |> assign(:tile_id, nil) |> wrap(:noreply)
  end

  # The status, because a draft whose dates have gone by counts as finished.
  defp load(socket) do
    with {:ok, id} <- Ecto.UUID.cast(socket.assigns.event_id),
         {:ok, %{status: status} = event} when status != :draft <-
           Bingo.get_event(id, load: [:phase]) do
      socket
      |> assign(
        page_title: event.name,
        event_id: id,
        event: event,
        scoreboard: if(event.phase in [:running, :finished], do: Scoreboard.build(event.id))
      )
      |> assign_team()
      |> schedule_catch_up()
    else
      _not_public ->
        socket
        |> assign(event: nil, scoreboard: nil)
        |> put_flash(:error, dgettext("boards", "There is no such board."))
        |> redirect(to: ~p"/")
    end
  end

  # The one in the URL, or else the one ahead. Whoever that is stays on screen when
  # another team overtakes it, until it is gone.
  defp assign_team(%{assigns: %{scoreboard: nil}} = socket), do: assign(socket, :team_id, nil)

  defp assign_team(%{assigns: assigns} = socket) do
    ids = assigns.scoreboard |> Scoreboard.standings() |> Enum.map(& &1.team.id)

    team_id =
      Enum.find(ids, &(to_string(&1) == assigns.team_param)) ||
        Enum.find(ids, List.first(ids), &(&1 == assigns.team_id))

    assign(socket, :team_id, team_id)
  end

  defp schedule_catch_up(socket) do
    if timer = socket.assigns.catch_up_timer, do: Process.cancel_timer(timer)

    timer =
      if connected?(socket) do
        Process.send_after(self(), :catch_up, catch_up_in(socket.assigns.event))
      end

    assign(socket, :catch_up_timer, timer)
  end

  defp catch_up_in(event) do
    now = DateTime.utc_now()

    [event.starts_at, event.ends_at]
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&(DateTime.diff(&1, now, :millisecond) + @clock_margin))
    |> Enum.filter(&(&1 > 0))
    |> Enum.min(fn -> @longest_wait end)
    |> min(@longest_wait)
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

        <.team_tabs :if={@team_id} scoreboard={@scoreboard} team_id={@team_id} controls="board" />

        <div
          :if={@scoreboard}
          id="board"
          role={@team_id && "tabpanel"}
          aria-labelledby={@team_id && "team-tab-#{@team_id}"}
        >
          <.slim_board scoreboard={@scoreboard} team_id={@team_id} open_tile_id={@tile_id} />
        </div>
      </section>

      <.tile_panel
        :if={tile = open_tile(@scoreboard, @tile_id)}
        scoreboard={@scoreboard}
        tile={tile}
        team_id={@team_id}
      />
    </Layouts.Landing.shell>
    """
  end

  # Looked up on every render, as a change may have taken it off the board.
  defp open_tile(nil, _tile_id), do: nil
  defp open_tile(scoreboard, id), do: Enum.find(scoreboard.board.tiles, &(&1.id == id))

  defp waiting(%{phase: :open}) do
    dgettext("boards", "The board is revealed when the event starts.")
  end

  defp waiting(_event), do: dgettext("boards", "This event has no board yet.")
end
