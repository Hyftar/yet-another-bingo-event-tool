defmodule YabetWeb.PlayerLive do
  @moduledoc """
  Who has played on which OSRS accounts, over every event, and where a name change is
  reported to Wise Old Man.

  The search, the page and the open player all live in the URL. What Wise Old Man says
  about renames is asked for once a player is opened, without holding up the page.
  """

  use YabetWeb, :live_view

  alias Yabet.Bingo.PlayerDirectory
  alias Yabet.Osrs.NameChanges

  require Logger

  @page_size 50
  @furthest_page 10_000

  # WOM accepts most renames within seconds of hearing about them.
  @check_after [:timer.seconds(5), :timer.seconds(30)]

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    socket
    |> assign(page_title: dgettext("players", "Players"))
    |> assign(selected: nil, name_changes: %{}, rename: nil, submitting?: false)
    |> wrap(:ok)
  end

  @impl Phoenix.LiveView
  def handle_params(params, _uri, socket) do
    socket
    |> assign(:query, clean(params["q"]))
    |> load_page(page_number(params["page"]))
    |> select(clean(params["player"]))
    |> wrap(:noreply)
  end

  @impl Phoenix.LiveView
  def handle_event("search", params, socket) do
    socket
    |> push_patch(
      to: players_path(clean(params["q"]), 1, selected_id(socket.assigns)),
      replace: true
    )
    |> wrap(:noreply)
  end

  # Already on it.
  def handle_event("check-renames", _params, %{assigns: %{name_changes: none}} = socket)
      when none == %{} do
    {:noreply, socket}
  end

  def handle_event("check-renames", _params, socket) do
    socket |> assign(:name_changes, %{}) |> ask_for_renames() |> wrap(:noreply)
  end

  def handle_event("rename-account", %{"account" => id}, socket) do
    socket |> assign(:rename, %{account_id: id, name: "", error: nil}) |> wrap(:noreply)
  end

  # Kept, or the next update of the page would empty the field.
  def handle_event("edit-rename", %{"account_id" => id, "new_name" => name}, socket) do
    case socket.assigns.rename do
      %{account_id: ^id} = rename -> {:noreply, assign(socket, :rename, %{rename | name: name})}
      _closed -> {:noreply, socket}
    end
  end

  def handle_event("cancel-rename", _params, socket) do
    socket |> assign(:rename, nil) |> wrap(:noreply)
  end

  # Once at a time: a second press would report it twice.
  def handle_event("submit-rename", _params, %{assigns: %{submitting?: true}} = socket) do
    {:noreply, socket}
  end

  def handle_event("submit-rename", %{"account_id" => id, "new_name" => name}, socket) do
    # Ids come from the browser, and only accounts on screen are its to rename.
    case Enum.find(accounts(socket), &(&1.id == id)) do
      nil ->
        {:noreply, socket}

      account ->
        player_id = selected_id(socket.assigns)

        socket
        |> assign(submitting?: true, rename: %{account_id: id, name: name, error: nil})
        |> start_async(:submit_rename, fn ->
          {player_id, account, NameChanges.submit(account, name)}
        end)
        |> wrap(:noreply)
    end
  end

  @impl Phoenix.LiveView
  def handle_info({:check_renames, id}, socket) do
    socket |> check_renames(id) |> wrap(:noreply)
  end

  # Another player may have been opened while WOM was answering, which has started a
  # request of its own under this name and dropped this one.
  @impl Phoenix.LiveView
  def handle_async(:renames, {:ok, results}, socket) do
    changes =
      Map.new(results, fn
        {id, {:ok, changes}} ->
          {id, changes}

        {id, {:error, reason}} ->
          Logger.warning("PlayerLive: could not read name changes from WOM: #{inspect(reason)}")
          {id, :error}
      end)

    # Reading them may have brought an account up to date with a new name.
    socket
    |> assign(:name_changes, changes)
    |> load_page(socket.assigns.page)
    |> reload_selected()
    |> wrap(:noreply)
  end

  def handle_async(:renames, {:exit, reason}, socket) do
    Logger.error("PlayerLive: reading name changes crashed: #{inspect(reason)}")
    changes = Map.new(accounts(socket), &{&1.id, :error})
    socket |> assign(:name_changes, changes) |> wrap(:noreply)
  end

  # Another player, or another account, may be on screen by the time WOM answers.
  def handle_async(:submit_rename, {:ok, {player_id, account, :ok}}, socket) do
    for delay <- @check_after do
      Process.send_after(self(), {:check_renames, player_id}, delay)
    end

    socket
    |> assign(submitting?: false, rename: close(socket.assigns.rename, account.id))
    |> put_flash(
      :info,
      dgettext("players", "Wise Old Man will review the new name of %{name}.",
        name: account.display_name
      )
    )
    |> check_renames(player_id)
    |> wrap(:noreply)
  end

  def handle_async(:submit_rename, {:ok, {_player_id, account, {:error, reason}}}, socket) do
    socket |> reload_selected() |> refused(account.id, explain(reason)) |> wrap(:noreply)
  end

  def handle_async(:submit_rename, {:exit, reason}, socket) do
    Logger.error("PlayerLive: reporting a name change crashed: #{inspect(reason)}")
    socket |> refused(nil, explain(:crashed)) |> wrap(:noreply)
  end

  defp close(%{account_id: id}, id), do: nil
  defp close(rename, _id), do: rename

  # Shown in the form if it is still the one on screen.
  defp refused(socket, id, message) do
    socket = assign(socket, :submitting?, false)

    case socket.assigns.rename do
      %{account_id: ^id} = rename -> assign(socket, :rename, %{rename | error: message})
      _closed -> put_flash(socket, :error, message)
    end
  end

  defp explain(:invalid_name) do
    dgettext(
      "players",
      "A name has 1 to 12 letters, digits, spaces, hyphens or underscores, with a letter or digit at both ends."
    )
  end

  defp explain(:same_name), do: dgettext("players", "That is the name it already has.")

  defp explain(:name_moved) do
    dgettext(
      "players",
      "Nothing was sent: Wise Old Man has this account under another name by now, shown above."
    )
  end

  # WOM's reasons are in English only, but they are the ones that say what is wrong.
  defp explain({:bad_request, message}) do
    dgettext("players", "Wise Old Man refused it: %{reason}", reason: message)
  end

  defp explain(reason) do
    Logger.error("PlayerLive: could not report a name change to WOM: #{inspect(reason)}")
    dgettext("players", "Wise Old Man could not be told. Try again in a minute.")
  end

  defp load_page(socket, number) do
    {players, count} =
      PlayerDirectory.search(socket.assigns.query,
        limit: @page_size,
        offset: (number - 1) * @page_size
      )

    pages = max(ceil(count / @page_size), 1)

    if number > pages do
      load_page(socket, pages)
    else
      assign(socket, players: players, count: count, page: number, pages: pages)
    end
  end

  # Searching and paging keep the player open, and are no reason to ask WOM again.
  defp select(socket, id) do
    if id == (selected_id(socket.assigns) || "") do
      socket
    else
      selected = if id != "", do: PlayerDirectory.get(id)

      socket
      |> assign(selected: selected, name_changes: %{}, rename: nil)
      |> ask_for_renames()
    end
  end

  defp reload_selected(socket) do
    case selected_id(socket.assigns) do
      nil -> socket
      id -> assign(socket, :selected, PlayerDirectory.get(id))
    end
  end

  defp check_renames(socket, player_id) do
    if selected_id(socket.assigns) == player_id, do: ask_for_renames(socket), else: socket
  end

  defp ask_for_renames(socket) do
    accounts = accounts(socket)

    if connected?(socket) and accounts != [] do
      start_async(socket, :renames, fn -> Enum.map(accounts, &{&1.id, NameChanges.list(&1)}) end)
    else
      socket
    end
  end

  defp accounts(%{assigns: %{selected: nil}}), do: []
  defp accounts(%{assigns: %{selected: player}}), do: Enum.map(player.matches, & &1.account)

  defp selected_id(%{selected: nil}), do: nil
  defp selected_id(%{selected: player}), do: player.discord_user_id

  # Postgres refuses text with a null byte in it.
  defp clean(value) when is_binary(value) do
    value |> String.replace("\0", "") |> String.trim() |> String.slice(0, 100)
  end

  defp clean(_value), do: ""

  defp page_number(value) when is_binary(value) do
    case Integer.parse(value) do
      {number, ""} -> number |> max(1) |> min(@furthest_page)
      _not_a_number -> 1
    end
  end

  defp page_number(_value), do: 1

  defp players_path(query, page, player_id) do
    params =
      for {key, value} <- [q: query, page: page, player: player_id],
          value not in ["", 1, nil],
          do: {key, value}

    ~p"/app/players?#{params}"
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <Layouts.Admin.shell flash={@flash} current_user={@current_user} active={:players}>
      <.header>
        {dgettext("players", "Players")}
        <:subtitle>
          {dgettext("players", "Which OSRS accounts each Discord user has played on.")}
        </:subtitle>
      </.header>

      <form id="player-search" phx-change="search" phx-submit="search" phx-auto-recover="ignore">
        <.input
          id="player-query"
          name="q"
          value={@query}
          type="search"
          label={dgettext("players", "Discord name or ID, or any OSRS name past or present")}
          phx-debounce="200"
          autocomplete="off"
        />
      </form>

      <div class={[
        "grid grid-cols-1 items-start gap-6",
        @selected && "lg:grid-cols-[minmax(0,1fr)_26rem]"
      ]}>
        <.player_details
          :if={@selected}
          player={@selected}
          name_changes={@name_changes}
          form={@rename}
          submitting?={@submitting?}
          timezone={@timezone}
          close={players_path(@query, @page, nil)}
          path_to={&players_path(@query, @page, &1)}
        />

        <section class="min-w-0 space-y-3">
          <p id="player-count" tabindex="-1" class="text-sm text-base-content/70 outline-none">
            {dngettext("players", "%{count} player", "%{count} players", @count)}
          </p>

          <ul
            :if={@players != []}
            id="players"
            class="divide-y divide-base-200 rounded-box border border-base-300"
          >
            <li :for={player <- @players} id={"players-#{player.discord_user_id}"}>
              <.link
                patch={players_path(@query, @page, player.discord_user_id)}
                aria-current={selected_id(assigns) == player.discord_user_id && "true"}
                class={[
                  "flex flex-wrap items-center gap-x-4 gap-y-1 px-3 py-2 transition-colors hover:bg-base-200",
                  selected_id(assigns) == player.discord_user_id && "bg-base-200"
                ]}
              >
                <span class="min-w-0 flex-1 basis-40 truncate font-medium">
                  {player.discord_username || dgettext("players", "Unknown Discord name")}
                </span>
                <span class="min-w-0 flex-1 basis-40 truncate text-sm text-base-content/70">
                  {account_names(player)}
                </span>
              </.link>
            </li>
          </ul>

          <.empty_state
            :if={@players == [] and @query != ""}
            title={dgettext("players", "No player matches")}
            icon="hero-magnifying-glass"
          >
            {dgettext("players", "Try part of a name.")}
          </.empty_state>
          <.empty_state
            :if={@players == [] and @query == ""}
            title={dgettext("players", "No players yet")}
            icon="hero-users"
          >
            {dgettext("players", "They appear here once they use /register in Discord.")}
          </.empty_state>

          <.pager
            id="player-pages"
            page={@page}
            pages={@pages}
            path_to={&players_path(@query, &1, selected_id(assigns))}
            top="#player-count"
          />
        </section>
      </div>
    </Layouts.Admin.shell>
    """
  end

  defp account_names(%{matches: []}), do: dgettext("players", "No account on record")

  defp account_names(%{matches: matches}),
    do: Enum.map_join(matches, ", ", & &1.account.display_name)
end
