defmodule YabetWeb.ItemLive do
  @moduledoc """
  Browses the imported OSRS items, and shows everything stored about one of them.

  Read-only: the rows mirror the OSRS Wiki, and the next import would undo an edit.
  The filters, the page and the open item all live in the URL.
  """

  use YabetWeb, :live_view

  alias Yabet.Osrs
  alias Yabet.Osrs.Wiki
  alias YabetWeb.ItemFilters

  @page_size 50
  @furthest_page 10_000

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    socket
    |> assign(page_title: dgettext("items", "Items"), log_tabs: Osrs.collection_log_tabs())
    |> stream(:items, [])
    |> wrap(:ok)
  end

  @impl Phoenix.LiveView
  def handle_params(params, _uri, socket) do
    socket
    |> assign(:filters, ItemFilters.from_params(params, socket.assigns.log_tabs))
    |> assign_selected(params["item"])
    |> load_page(page_number(params["page"]))
    |> wrap(:noreply)
  end

  # Narrowing starts over at the first page, and keeps the open item open.
  @impl Phoenix.LiveView
  def handle_event("filter", params, socket) do
    filters = ItemFilters.from_params(params, socket.assigns.log_tabs)

    socket
    |> push_patch(to: items_path(filters, 1, socket.assigns.selected), replace: true)
    |> wrap(:noreply)
  end

  defp load_page(socket, number) do
    page = browse(socket, number)
    pages = max(ceil(page.count / @page_size), 1)

    if number > pages do
      load_page(socket, pages)
    else
      socket
      |> assign(page: number, pages: pages, count: page.count)
      |> assign(:form, to_form(socket.assigns.filters))
      |> stream(:items, page.results, reset: true)
    end
  end

  defp browse(socket, number) do
    socket.assigns.filters
    |> ItemFilters.to_arguments()
    |> Osrs.browse_items!(
      page: [limit: @page_size, offset: (number - 1) * @page_size, count: true],
      actor: socket.assigns.current_user
    )
  end

  defp assign_selected(socket, id) do
    opts = [actor: socket.assigns.current_user]

    with {:ok, id} <- Ecto.UUID.cast(id),
         {:ok, item} <- Osrs.get_item(id, opts) do
      variants = item.name |> Osrs.list_items_named!(opts) |> Enum.reject(&(&1.id == item.id))
      assign(socket, selected: item, variants: variants)
    else
      _no_such_item -> assign(socket, selected: nil, variants: [])
    end
  end

  defp page_number(value) when is_binary(value) do
    case Integer.parse(value) do
      {number, ""} -> number |> max(1) |> min(@furthest_page)
      _not_a_number -> 1
    end
  end

  defp page_number(_value), do: 1

  defp items_path(filters, page, item) do
    filters
    |> then(&if(page > 1, do: Map.put(&1, "page", page), else: &1))
    |> then(&if(item, do: Map.put(&1, "item", item.id), else: &1))
    |> then(&~p"/app/items?#{&1}")
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <Layouts.Admin.shell flash={@flash} current_user={@current_user} active={:items}>
      <.header>
        {dgettext("items", "Items")}
        <:subtitle>
          {dgettext(
            "items",
            "What the OSRS Wiki says about every item, as of the last import."
          )}
        </:subtitle>
      </.header>

      <%!-- Not recovered after a reconnect: the URL has it all, and replaying it as a
      change would go back to the first page. --%>
      <.form
        for={@form}
        id="item-filters"
        phx-auto-recover="ignore"
        phx-change="filter"
        phx-submit="filter"
        class="grid items-end gap-x-3 sm:grid-cols-2 lg:grid-cols-[2fr_1fr_1fr_1fr_1fr]"
      >
        <.input
          field={@form[:q]}
          type="search"
          label={dgettext("items", "Name or game ID")}
          phx-debounce="200"
          autocomplete="off"
        />
        <.input
          field={@form[:log]}
          type="select"
          label={dgettext("bingo", "Collection log")}
          options={log_options(@log_tabs)}
        />
        <.input
          field={@form[:members]}
          type="select"
          label={dgettext("items", "Access")}
          options={yes_no(dgettext("bingo", "Members"), dgettext("bingo", "Free to play"))}
        />
        <.input
          field={@form[:tradeable]}
          type="select"
          label={dgettext("items", "Trading")}
          options={yes_no(dgettext("bingo", "Tradeable"), dgettext("bingo", "Untradeable"))}
        />
        <.input
          field={@form[:obtainable]}
          type="select"
          label={dgettext("items", "Availability")}
          options={
            yes_no(dgettext("items", "In the main game"), dgettext("bingo", "Not in the main game"))
          }
        />
      </.form>

      <div class={[
        "grid grid-cols-1 items-start gap-6",
        @selected && "lg:grid-cols-[minmax(0,1fr)_22rem]"
      ]}>
        <.item_details
          :if={@selected}
          item={@selected}
          variants={@variants}
          timezone={@timezone}
          close={items_path(@filters, @page, nil)}
          path_to={&items_path(@filters, @page, &1)}
        />

        <section class="min-w-0 space-y-3">
          <div class="flex items-center justify-between gap-4 text-sm">
            <span id="item-count" tabindex="-1" class="text-base-content/70 tabular-nums outline-none">
              {dngettext("items", "%{count} item", "%{count} items", @count)}
            </span>
            <.link
              :if={@filters != %{}}
              id="clear-filters"
              patch={items_path(%{}, 1, @selected)}
              class="link link-hover"
            >
              {dgettext("items", "Clear filters")}
            </.link>
          </div>

          <ul
            id="items"
            phx-update="stream"
            class={[
              "divide-y divide-base-200 rounded-box border border-base-300",
              @count == 0 && "hidden"
            ]}
          >
            <li :for={{dom_id, item} <- @streams.items} id={dom_id}>
              <.link
                patch={items_path(@filters, @page, item)}
                aria-current={@selected && @selected.id == item.id && "true"}
                class={[
                  "flex flex-wrap items-center gap-x-4 gap-y-1 px-3 py-2 transition-colors hover:bg-base-200",
                  @selected && @selected.id == item.id && "bg-base-200"
                ]}
              >
                <span class="min-w-0 flex-1 basis-60"><.item_name item={item} /></span>
                <.item_tags item={item} />
                <span class="w-14 text-right text-xs text-base-content/60 tabular-nums">
                  {item.game_id}
                </span>
              </.link>
            </li>
          </ul>

          <.empty_state
            :if={@count == 0 and @filters != %{}}
            title={dgettext("items", "No item matches")}
            icon="hero-magnifying-glass"
          >
            {dgettext("items", "Try another name, or fewer filters.")}
          </.empty_state>
          <.empty_state
            :if={@count == 0 and @filters == %{}}
            title={dgettext("items", "No items yet")}
            icon="hero-archive-box"
          >
            {dgettext("items", "Run mix yabet.import_items to fetch them from the OSRS Wiki.")}
          </.empty_state>

          <nav
            :if={@pages > 1}
            id="item-pages"
            aria-label={dgettext("items", "Pages")}
            class="flex items-center justify-center gap-3 text-sm"
          >
            <.page_link
              id="previous-page"
              enabled?={@page > 1}
              to={items_path(@filters, @page - 1, @selected)}
            >
              {dgettext("items", "Previous")}
            </.page_link>
            <span class="tabular-nums">
              {dgettext("items", "Page %{page} of %{pages}", page: @page, pages: @pages)}
            </span>
            <.page_link
              id="next-page"
              enabled?={@page < @pages}
              to={items_path(@filters, @page + 1, @selected)}
            >
              {dgettext("items", "Next")}
            </.page_link>
          </nav>
        </section>
      </div>
    </Layouts.Admin.shell>
    """
  end

  attr :id, :string, required: true
  attr :enabled?, :boolean, required: true
  attr :to, :string, required: true
  slot :inner_block, required: true

  # A patch leaves the scroll position alone, which would be the end of the new page.
  defp page_link(assigns) do
    ~H"""
    <.link
      :if={@enabled?}
      id={@id}
      patch={@to}
      phx-click={JS.focus(to: "#item-count")}
      class="btn btn-sm"
    >
      {render_slot(@inner_block)}
    </.link>
    <span :if={not @enabled?} class="btn btn-sm btn-disabled" aria-disabled="true">
      {render_slot(@inner_block)}
    </span>
    """
  end

  attr :item, Yabet.Osrs.Item, required: true
  attr :variants, :list, required: true
  attr :timezone, :string, required: true
  attr :close, :string, required: true
  attr :path_to, :any, required: true, doc: "the path that opens a given item"

  # Takes the focus as it opens, which also scrolls to it. The row it was opened from
  # cannot keep it, being replaced along with the rest of the list. The id holds the
  # item's, so that going from one to the next counts as opening.
  #
  # First in the markup so that it opens above the list on a narrow screen, and
  # stays in view beside it on a wide one.
  defp item_details(assigns) do
    ~H"""
    <aside
      id="item-details"
      class="card border border-base-300 bg-base-100 lg:sticky lg:top-4 lg:order-last lg:max-h-[calc(100dvh-2rem)] lg:overflow-y-auto"
    >
      <div
        id={"item-#{@item.id}"}
        tabindex="-1"
        phx-mounted={JS.focus()}
        class="card-body gap-4 outline-none"
      >
        <div class="flex items-start gap-3">
          <span class="flex size-16 shrink-0 items-center justify-center rounded-field bg-base-200 p-2 dark:bg-base-content/12">
            <img
              :if={@item.image}
              src={Wiki.image_url(@item.image)}
              alt=""
              class="size-full object-contain [image-rendering:pixelated]"
            />
          </span>
          <div class="min-w-0 flex-1">
            <h2 class="text-lg leading-tight font-semibold break-words">{@item.name}</h2>
            <p :if={@item.variant} class="text-sm text-base-content/60">{@item.variant}</p>
          </div>
          <.link
            id="close-item"
            patch={@close}
            phx-click={JS.focus(to: "#item-count")}
            class="btn btn-ghost btn-xs btn-square"
            aria-label={dgettext("items", "Close")}
          >
            <.icon name="hero-x-mark" class="size-4" />
          </.link>
        </div>

        <p :if={@item.examine} class="text-sm italic text-base-content/80">{@item.examine}</p>

        <dl class="grid grid-cols-[auto_1fr] gap-x-4 gap-y-2 text-sm [&_dt]:text-base-content/60">
          <dt>{dgettext("items", "Game ID")}</dt>
          <dd class="tabular-nums">{@item.game_id}</dd>
          <dt>{dgettext("items", "Access")}</dt>
          <dd>
            {if(@item.members,
              do: dgettext("bingo", "Members"),
              else: dgettext("bingo", "Free to play")
            )}
          </dd>
          <dt>{dgettext("items", "Trading")}</dt>
          <dd>
            {if(@item.tradeable,
              do: dgettext("bingo", "Tradeable"),
              else: dgettext("bingo", "Untradeable")
            )}
          </dd>
          <dt>{dgettext("items", "Availability")}</dt>
          <dd class={[not @item.obtainable && "text-error"]}>
            {if(@item.obtainable,
              do: dgettext("items", "In the main game"),
              else: dgettext("bingo", "Not in the main game")
            )}
          </dd>
          <dt>{dgettext("bingo", "Collection log")}</dt>
          <dd id="item-log">
            <span :if={not @item.collection_log}>{dgettext("items", "Not on it")}</span>
            <span :if={@item.collection_log and @item.collection_log_tabs == []}>
              {dgettext("items", "On it")}
            </span>
            <.link
              :for={tab <- @item.collection_log_tabs}
              patch={items_path(%{"log" => tab}, 1, @item)}
              class="link link-hover block"
              title={dgettext("items", "Everything on this page of the log")}
            >
              {tab}
            </.link>
          </dd>
          <dt>{dgettext("items", "Main version")}</dt>
          <dd>
            {if(@item.default_variant, do: dgettext("items", "Yes"), else: dgettext("items", "No"))}
          </dd>
          <dt>{dgettext("items", "Image")}</dt>
          <dd class="break-words">{@item.image || dgettext("items", "None")}</dd>
          <dt>{dgettext("items", "First imported")}</dt>
          <dd>{format_date(@item.inserted_at, @timezone)}</dd>
          <dt>{dgettext("items", "Changed by import")}</dt>
          <dd>{format_date(@item.updated_at, @timezone)}</dd>
        </dl>

        <div :if={@variants != []} class="space-y-1">
          <h3 class="text-sm font-medium">
            {dgettext("items", "Also called %{name}", name: @item.name)}
          </h3>
          <ul id="item-variants" class="max-h-48 overflow-y-auto text-sm">
            <li :for={variant <- @variants}>
              <.link
                patch={@path_to.(variant)}
                class="flex justify-between gap-3 rounded-field px-2 py-1 hover:bg-base-200"
              >
                <span class="truncate">{variant.variant || dgettext("items", "No version name")}</span>
                <span class="text-base-content/60 tabular-nums">{variant.game_id}</span>
              </.link>
            </li>
          </ul>
        </div>

        <.link
          href={Wiki.item_url(@item.game_id)}
          target="_blank"
          rel="noopener noreferrer"
          class="btn btn-sm"
        >
          {dgettext("items", "Open on the OSRS Wiki")}
          <.icon name="hero-arrow-top-right-on-square" class="size-4" />
        </.link>
      </div>
    </aside>
    """
  end

  defp yes_no(yes, no), do: [{any(), ""}, {yes, "yes"}, {no, "no"}]

  defp log_options(tabs) do
    [
      {any(), ""},
      {dgettext("items", "On it"), "yes"},
      {dgettext("items", "Not on it"), "no"},
      {dgettext("items", "Pages"), tabs}
    ]
  end

  defp any, do: dgettext("items", "Any")
end
