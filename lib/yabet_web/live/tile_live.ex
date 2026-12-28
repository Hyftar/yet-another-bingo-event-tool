defmodule YabetWeb.TileLive do
  @moduledoc """
  The editor for one tile: its name, the goals that complete it, and which teams
  have.

  Goals and groups save as they are changed. There is no draft to submit, so
  dragging something around cannot be lost by navigating away.
  """

  use YabetWeb, :live_view

  alias Yabet.Bingo
  alias Yabet.Bingo.RemovedRequirement
  alias Yabet.Bingo.Scoreboard
  alias Yabet.Bingo.SubmissionNotifier
  alias Yabet.Osrs
  alias Yabet.Osrs.Metric

  # Everything `configure-requirement` may change. The rest of the params are not
  # the browser's to set.
  @settings ~w(operator required_count quantity target)

  @filters ~w(collection_log_only tradeable_only free_to_play_only obtainable_only)
  @default_search %{"query" => "", "obtainable_only" => "true"}

  @impl Phoenix.LiveView
  def mount(%{"event_id" => event_id, "id" => id}, _session, socket) do
    if connected?(socket), do: SubmissionNotifier.subscribe()

    with {:ok, event_id} <- Ecto.UUID.cast(event_id),
         {:ok, event} <- Bingo.get_event(event_id, actor: socket.assigns.current_user),
         socket = socket |> assign(event: event, tile_id: id, tile: nil) |> load_tile(),
         %{} = tile <- socket.assigns.tile do
      socket
      |> assign(page_title: tile.name || dgettext("board", "Untitled tile"))
      |> assign(team_id: nil, adding: nil, added: nil, removed: [])
      |> assign(search: to_form(@default_search, as: :search), searched?: false)
      |> stream(:items, [])
      |> assign_form()
      |> wrap(:ok)
    else
      _not_found ->
        socket
        |> put_flash(:error, dgettext("board", "That tile does not exist."))
        |> push_navigate(to: ~p"/app")
        |> wrap(:ok)
    end
  end

  @impl Phoenix.LiveView
  def handle_info(:submissions_changed, socket), do: socket |> load_tile() |> wrap(:noreply)

  @impl Phoenix.LiveView
  def handle_event("validate-tile", %{"form" => params}, socket) do
    socket
    |> assign(:form, AshPhoenix.Form.validate(socket.assigns.form, params))
    |> wrap(:noreply)
  end

  def handle_event("save-tile", %{"form" => params}, socket) do
    case AshPhoenix.Form.submit(socket.assigns.form, params: params) do
      {:ok, _tile} ->
        socket
        |> load_tile()
        |> assign_form()
        |> put_flash(:info, dgettext("board", "Tile saved."))
        |> wrap(:noreply)

      {:error, form} ->
        socket |> assign(:form, form) |> wrap(:noreply)
    end
  end

  def handle_event("view-team", %{"team_id" => team_id}, socket) do
    socket |> assign(:team_id, find_team_id(socket, team_id)) |> wrap(:noreply)
  end

  def handle_event("add-group", %{"parent" => parent_id}, socket) do
    with_requirement(socket, parent_id, fn parent ->
      Bingo.add_group(%{parent_id: parent.id}, opts(socket))
    end)
  end

  def handle_event("open-add", %{"parent" => parent_id, "kind" => kind}, socket)
      when kind in ["item", "metric"] do
    socket
    |> assign(adding: %{parent_id: parent_id, kind: kind}, added: nil, searched?: false)
    |> assign(:search, to_form(@default_search, as: :search))
    |> stream(:items, [], reset: true)
    |> wrap(:noreply)
  end

  def handle_event("choose-image", _params, socket) do
    socket
    |> assign(adding: %{parent_id: nil, kind: "image"}, added: nil, searched?: false)
    |> assign(:search, to_form(@default_search, as: :search))
    |> stream(:items, [], reset: true)
    |> wrap(:noreply)
  end

  def handle_event("set-image", %{"id" => item_id}, socket), do: set_image(socket, item_id)
  def handle_event("clear-image", _params, socket), do: set_image(socket, nil)

  def handle_event("close-add", _params, socket) do
    socket |> assign(:adding, nil) |> wrap(:noreply)
  end

  def handle_event("search-items", %{"search" => params}, socket) do
    query = String.trim(params["query"] || "")

    items =
      if query == "" do
        []
      else
        filters = Map.new(@filters, &{&1, params[&1] == "true"})
        Osrs.search_items!(query, filters, opts(socket))
      end

    socket
    |> assign(search: to_form(params, as: :search), searched?: query != "")
    |> stream(:items, items, reset: true)
    |> wrap(:noreply)
  end

  # Leaves the picker open: "any one of these six" is six searches in a row.
  def handle_event("add-item", %{"id" => item_id}, %{assigns: %{adding: %{}}} = socket) do
    with_requirement(socket, socket.assigns.adding.parent_id, fn parent ->
      Bingo.add_item_goal(
        %{parent_id: parent.id, item_id: item_id},
        [load: [:item]] ++ opts(socket)
      )
    end)
  end

  def handle_event("add-metric", %{"goal" => params}, %{assigns: %{adding: %{}}} = socket) do
    with_requirement(socket, socket.assigns.adding.parent_id, fn parent ->
      Bingo.add_metric_goal(
        %{parent_id: parent.id, metric: params["metric"], target: params["target"]},
        opts(socket)
      )
    end)
  end

  def handle_event("configure-requirement", %{"requirement_id" => id} = params, socket) do
    with_requirement(socket, id, fn requirement ->
      # A number halfway through being retyped is empty, not a request to clear it.
      settings = params |> Map.take(@settings) |> Map.reject(fn {_key, value} -> value == "" end)
      Bingo.configure_requirement(requirement, settings, opts(socket))
    end)
  end

  def handle_event("move-requirement", params, socket) do
    %{"id" => id, "parent_id" => parent_id, "index" => index} = params

    with_requirement(socket, id, fn requirement ->
      Bingo.move_requirement(requirement.id, parent_id, index, opts(socket))
    end)
  end

  def handle_event("remove-requirement", %{"id" => id}, socket) do
    case find_requirement(socket, id) do
      nil ->
        socket |> load_tile() |> wrap(:noreply)

      requirement ->
        case RemovedRequirement.remove(requirement, opts(socket)) do
          {:ok, removed} ->
            socket |> update(:removed, &[removed | &1]) |> load_tile() |> wrap(:noreply)

          {:error, _reason} ->
            socket |> load_tile() |> not_removed(id) |> wrap(:noreply)
        end
    end
  end

  # The latest first, so a goal comes back after the group it was in. One that will
  # not go back moves to the end: it is kept, and the others can still be reached.
  def handle_event("undo-remove", _params, %{assigns: %{removed: [latest | earlier]}} = socket) do
    case RemovedRequirement.restore(latest, opts(socket)) do
      :ok ->
        socket |> assign(:removed, earlier) |> load_tile()

      {:error, _reason} ->
        socket
        |> assign(:removed, earlier ++ [latest])
        |> load_tile()
        |> put_flash(
          :error,
          dgettext("board", "That could not be put back: the group it was in is gone.")
        )
    end
    |> wrap(:noreply)
  end

  def handle_event("undo-remove", _params, socket), do: wrap(socket, :noreply)

  def handle_event("force-complete", %{"team" => team_id}, socket) do
    case find_team_id(socket, team_id) do
      nil -> :ok
      id -> Bingo.force_complete_tile!(socket.assigns.tile.id, id, opts(socket))
    end

    socket |> load_tile() |> wrap(:noreply)
  end

  def handle_event("undo-force-complete", %{"team" => team_id}, socket) do
    case find_team_id(socket, team_id) do
      nil -> :ok
      id -> Bingo.undo_force_complete(socket.assigns.tile.id, id, opts(socket))
    end

    socket |> load_tile() |> wrap(:noreply)
  end

  # Another admin may have removed it first, and then there is nothing to say.
  defp not_removed(socket, id) do
    if find_requirement(socket, id) do
      put_flash(
        socket,
        :error,
        dgettext(
          "board",
          "Approved submissions count towards this. Un-approve them or move them to another goal first."
        )
      )
    else
      socket
    end
  end

  defp set_image(socket, item_id) do
    socket = assign(socket, :adding, nil)

    case Bingo.set_tile_image(socket.assigns.tile, item_id, opts(socket)) do
      {:ok, _tile} ->
        socket

      {:error, _reason} ->
        put_flash(socket, :error, dgettext("board", "That change could not be saved."))
    end
    |> load_tile()
    |> wrap(:noreply)
  end

  # Ids come from the browser. Resolving them against the tile on screen is what
  # keeps this page from editing any other, and it settles the case where another
  # admin removed the thing a moment ago.
  defp with_requirement(socket, id, change) do
    case find_requirement(socket, id) do
      nil -> {:error, :gone}
      requirement -> change.(requirement)
    end
    |> case do
      {:error, _reason} ->
        socket
        |> load_tile()
        |> put_flash(:error, dgettext("board", "That change could not be saved."))

      :ok ->
        load_tile(socket)

      {:ok, requirement} ->
        socket |> assign(:added, requirement) |> load_tile()
    end
    |> wrap(:noreply)
  end

  defp find_requirement(socket, id) do
    Enum.find(socket.assigns.tile.requirements, &(&1.id == id))
  end

  defp find_team_id(socket, team_id) do
    Enum.find_value(socket.assigns.scoreboard.teams, fn team ->
      if to_string(team.id) == team_id, do: team.id
    end)
  end

  # Another admin resizing the board can take a blank tile away while it is open
  # here. What was last loaded stays on screen until the browser has moved on.
  defp load_tile(socket) do
    scoreboard = Scoreboard.build(socket.assigns.event.id, opts(socket))
    tiles = if scoreboard, do: scoreboard.board.tiles, else: []

    case Enum.find(tiles, &(&1.id == socket.assigns.tile_id)) do
      nil ->
        socket
        |> put_flash(:error, dgettext("board", "That tile does not exist."))
        |> push_navigate(to: ~p"/app/events/#{socket.assigns.event.id}")

      tile ->
        assign(socket, scoreboard: scoreboard, tile: tile)
    end
  end

  defp assign_form(socket) do
    form = AshPhoenix.Form.for_update(socket.assigns.tile, :update, opts(socket))
    assign(socket, :form, to_form(form))
  end

  defp opts(socket), do: [actor: socket.assigns.current_user]

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <Layouts.Admin.shell flash={@flash} current_user={@current_user} active={:events}>
      <div class="space-y-2">
        <.link
          navigate={~p"/app/events/#{@event.id}"}
          class="inline-flex items-center gap-1 text-sm link link-hover"
        >
          <.icon name="hero-arrow-left" class="size-4" /> {@event.name}
        </.link>
        <.header>{@tile.name || dgettext("board", "Untitled tile")}</.header>
      </div>

      <div class="grid items-start gap-6 lg:grid-cols-3">
        <section class="space-y-4 lg:col-span-2">
          <div class="flex flex-wrap items-end justify-between gap-4">
            <h2 class="text-lg font-semibold tracking-tight">
              {dgettext("board", "What completes it")}
            </h2>
            <form :if={@scoreboard.teams != []} id="view-team" phx-change="view-team">
              <select
                name="team_id"
                class="select select-sm"
                aria-label={dgettext("board", "Show progress for")}
              >
                {Phoenix.HTML.Form.options_for_select(
                  [
                    {dgettext("board", "Show a team's progress"), ""}
                    | Enum.map(@scoreboard.teams, &{&1.team_name, &1.id})
                  ],
                  @team_id
                )}
              </select>
            </form>
          </div>

          <div
            :if={metric_goals?(@tile) and is_nil(@event.wom_competition_id)}
            class="alert alert-warning"
          >
            <.icon name="hero-exclamation-triangle" class="size-5" />
            <span>
              {dgettext(
                "board",
                "Metric goals will not progress until the event has a Wise Old Man competition ID. Add one in the event's settings."
              )}
            </span>
          </div>

          <div
            :if={@removed != []}
            id="removed"
            role="status"
            class="flex items-center justify-between gap-3 rounded-box border border-base-300 px-3 py-2 text-sm"
          >
            <span class="min-w-0 truncate">{removed_message(hd(@removed))}</span>
            <button type="button" id="undo-remove" phx-click="undo-remove" class="btn btn-xs">
              <.icon name="hero-arrow-uturn-left" class="size-3" /> {dgettext("board", "Undo")}
            </button>
          </div>

          <.requirement_node
            node={@scoreboard.trees[@tile.id]}
            statuses={@team_id && Scoreboard.result(@scoreboard, @team_id, @tile.id).requirements}
          />
        </section>

        <aside class="space-y-6">
          <div class="card border border-base-300 bg-base-100">
            <div class="card-body">
              <.tile_image item={@tile.image_item} />
              <.form for={@form} id="tile-form" phx-change="validate-tile" phx-submit="save-tile">
                <.input field={@form[:name]} label={dgettext("board", "Name")} maxlength="100" />
                <.input
                  field={@form[:description]}
                  type="textarea"
                  rows="3"
                  label={dgettext("board", "Description")}
                />
                <.input
                  field={@form[:points]}
                  type="number"
                  min="0"
                  label={dgettext("board", "Points")}
                />
                <.button variant="primary">{dgettext("board", "Save")}</.button>
              </.form>
            </div>
          </div>

          <div
            :if={@scoreboard.teams != []}
            id="force-complete"
            class="card border border-base-300 bg-base-100"
          >
            <div class="card-body gap-3">
              <div>
                <h2 class="card-title text-base">{dgettext("board", "Completed by hand")}</h2>
                <p class="text-sm text-base-content/60">
                  {dgettext(
                    "board",
                    "Tiles complete on their own once enough submissions are approved. Force complete gives this one to a team regardless."
                  )}
                </p>
              </div>
              <ul class="divide-y divide-base-200">
                <li
                  :for={team <- @scoreboard.teams}
                  id={"team-#{team.id}"}
                  class="flex items-center justify-between gap-3 py-2"
                >
                  <.team_status
                    team={team}
                    result={Scoreboard.result(@scoreboard, team.id, @tile.id)}
                  />
                </li>
              </ul>
            </div>
          </div>
        </aside>
      </div>

      <.add_dialog
        :if={@adding}
        kind={@adding.kind}
        search={@search}
        searched?={@searched?}
        items={@streams.items}
        added={@added}
      />
    </Layouts.Admin.shell>
    """
  end

  attr :item, :any, required: true

  defp tile_image(assigns) do
    ~H"""
    <div id="tile-image" class="mb-2 space-y-2">
      <span class="label text-sm">{dgettext("board", "Image")}</span>
      <div class="flex flex-wrap items-center gap-2">
        <.item_name :if={@item} item={@item} />
        <button type="button" id="choose-image" phx-click="choose-image" class="btn btn-sm">
          {if(@item, do: dgettext("board", "Change"), else: dgettext("board", "Choose an item"))}
        </button>
        <button
          :if={@item}
          type="button"
          id="clear-image"
          phx-click="clear-image"
          class="btn btn-ghost btn-sm"
        >
          {dgettext("board", "Remove")}
        </button>
      </div>
    </div>
    """
  end

  attr :team, :map, required: true
  attr :result, :map, required: true

  defp team_status(assigns) do
    ~H"""
    <span class="min-w-0">
      <span class="block truncate text-sm font-medium">{@team.team_name}</span>
      <span class={["text-xs", if(@result.done?, do: "text-success", else: "text-base-content/60")]}>
        {cond do
          @result.forced? -> dgettext("board", "Completed by an admin")
          @result.done? -> dgettext("board", "Completed")
          true -> dgettext("board", "Not completed")
        end}
      </span>
    </span>
    <button
      :if={not @result.done?}
      type="button"
      id={"force-#{@team.id}"}
      phx-click="force-complete"
      phx-value-team={@team.id}
      class="btn btn-xs"
    >
      {dgettext("board", "Force complete")}
    </button>
    <button
      :if={@result.forced?}
      type="button"
      id={"undo-force-#{@team.id}"}
      phx-click="undo-force-complete"
      phx-value-team={@team.id}
      class="btn btn-xs"
    >
      {dgettext("board", "Undo")}
    </button>
    """
  end

  attr :kind, :string, required: true
  attr :search, :map, required: true
  attr :searched?, :boolean, required: true
  attr :items, :any, required: true
  attr :added, :map, default: nil

  defp add_dialog(assigns) do
    ~H"""
    <div
      id="add-goal"
      class="modal modal-open"
      role="dialog"
      aria-modal="true"
      phx-window-keydown="close-add"
      phx-key="escape"
    >
      <div class="modal-box flex max-h-[85vh] max-w-2xl flex-col gap-4">
        <div class="flex items-center justify-between">
          <h3 class="text-lg font-semibold">
            {dialog_title(@kind)}
          </h3>
          <button type="button" id="close-add" phx-click="close-add" class="btn btn-sm">
            {if(@kind == "image", do: dgettext("board", "Cancel"), else: dgettext("board", "Done"))}
          </button>
        </div>

        <p :if={@added} id="added" class="text-sm text-success">
          {dgettext("board", "Added %{name}.", name: goal_name(@added))}
        </p>

        <.item_picker
          :if={@kind in ["item", "image"]}
          pick={if(@kind == "image", do: "set-image", else: "add-item")}
          search={@search}
          searched?={@searched?}
          items={@items}
        />
        <.metric_form :if={@kind == "metric"} />
      </div>
      <div class="modal-backdrop" phx-click="close-add"></div>
    </div>
    """
  end

  defp dialog_title("item"), do: dgettext("board", "Add an item goal")
  defp dialog_title("metric"), do: dgettext("board", "Add a metric goal")
  defp dialog_title("image"), do: dgettext("board", "Choose an image")

  attr :pick, :string, required: true, doc: "the event a chosen item is sent with"
  attr :search, :map, required: true
  attr :searched?, :boolean, required: true
  attr :items, :any, required: true

  defp item_picker(assigns) do
    ~H"""
    <.form for={@search} id="item-search" phx-change="search-items" phx-submit="search-items">
      <.input
        field={@search[:query]}
        type="search"
        placeholder={dgettext("board", "Search by name")}
        phx-debounce="200"
        autocomplete="off"
        phx-mounted={JS.focus()}
      />
      <div class="flex flex-wrap gap-x-4">
        <.input
          field={@search[:obtainable_only]}
          type="checkbox"
          label={dgettext("board", "Main game only")}
        />
        <.input
          field={@search[:collection_log_only]}
          type="checkbox"
          label={dgettext("board", "Collection log only")}
        />
        <.input
          field={@search[:tradeable_only]}
          type="checkbox"
          label={dgettext("board", "Tradeable only")}
        />
        <.input
          field={@search[:free_to_play_only]}
          type="checkbox"
          label={dgettext("board", "Free to play only")}
        />
      </div>
    </.form>

    <div id="item-results" phx-update="stream" class="min-h-0 flex-1 overflow-y-auto">
      <p
        id="item-results-empty"
        class="hidden py-8 text-center text-sm text-base-content/60 only:block"
      >
        {if(@searched?,
          do: dgettext("board", "No item matches."),
          else: dgettext("board", "Start typing to find an item.")
        )}
      </p>
      <button
        :for={{dom_id, item} <- @items}
        id={dom_id}
        type="button"
        phx-click={@pick}
        phx-value-id={item.id}
        class="flex w-full items-center justify-between gap-3 rounded-field px-2 py-2 text-left hover:bg-base-200"
      >
        <.item_name item={item} />
        <.item_tags item={item} />
      </button>
    </div>
    """
  end

  defp metric_form(assigns) do
    ~H"""
    <.form for={%{}} as={:goal} id="metric-goal" phx-submit="add-metric" class="space-y-2">
      <.input
        id="goal-metric"
        name="goal[metric]"
        type="select"
        label={dgettext("board", "Metric")}
        options={metric_options()}
        value={nil}
      />
      <.input
        id="goal-target"
        name="goal[target]"
        type="number"
        min="1"
        required
        value={nil}
        label={dgettext("board", "Target, for the whole team")}
      />
      <.button variant="primary">{dgettext("board", "Add goal")}</.button>
    </.form>
    """
  end

  defp metric_options do
    for {label, kind} <- [
          {dgettext("board", "Skills (experience)"), :skill},
          {dgettext("board", "Bosses (kills)"), :boss},
          {dgettext("board", "Activities (score)"), :activity}
        ] do
      {label, Enum.map(Metric.of_kind(kind), &{Metric.label(&1), &1})}
    end
  end

  defp removed_message(%{requirements: [%{kind: :group} | _nested]}) do
    dgettext("board", "Removed a group.")
  end

  defp removed_message(%{requirements: [goal | _none]}) do
    dgettext("board", "Removed %{name}.", name: goal_name(goal))
  end

  defp goal_name(%{kind: :item, item: %{name: name}}), do: name
  defp goal_name(%{metric: metric}), do: Metric.label(metric)

  defp metric_goals?(tile), do: Enum.any?(tile.requirements, &(&1.kind == :metric))
end
