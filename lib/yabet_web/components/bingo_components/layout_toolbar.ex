defmodule YabetWeb.BingoComponents.LayoutToolbar do
  @moduledoc """
  The buttons over the board for rearranging its tiles.

  Sends `toggle-layout`, `shuffle-tiles` and `undo-layout`. It is always one line
  high, so that the board stays where it is when the buttons come and go.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.CoreComponents, only: [icon: 1]

  attr :arranging?, :boolean, required: true
  attr :undoable?, :boolean, default: false

  def layout_toolbar(assigns) do
    ~H"""
    <div id="layout-toolbar" class="flex h-8 items-center justify-end gap-2">
      <p :if={@arranging?} class="mr-auto min-w-0 truncate text-sm text-base-content/60 max-sm:hidden">
        {dgettext("board", "Drag a tile onto another to swap them.")}
      </p>
      <button
        :if={@arranging? and @undoable?}
        type="button"
        id="undo-layout"
        phx-click="undo-layout"
        class="btn btn-ghost btn-sm shrink-0"
      >
        <.icon name="hero-arrow-uturn-left" class="size-4" /> {dgettext("board", "Undo")}
      </button>
      <button
        :if={@arranging?}
        type="button"
        id="shuffle-tiles"
        phx-click="shuffle-tiles"
        class="btn btn-sm shrink-0"
      >
        <.icon name="hero-arrows-right-left" class="size-4" /> {dgettext("board", "Shuffle")}
      </button>
      <button
        type="button"
        id="toggle-layout"
        phx-click="toggle-layout"
        class={["btn btn-sm shrink-0", if(@arranging?, do: "btn-primary", else: "btn-ghost")]}
      >
        <%= if @arranging? do %>
          <.icon name="hero-check" class="size-4" /> {dgettext("board", "Done")}
        <% else %>
          <.icon name="hero-squares-2x2" class="size-4" /> {dgettext("board", "Edit layout")}
        <% end %>
      </button>
    </div>
    """
  end
end
