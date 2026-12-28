defmodule YabetWeb.BingoComponents.ItemTags do
  @moduledoc "The facts about an item that decide whether it belongs on a board, as badges."
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  attr :item, Yabet.Osrs.Item, required: true

  def item_tags(assigns) do
    ~H"""
    <span class="flex flex-wrap gap-1">
      <span
        :if={@item.collection_log}
        class="badge badge-soft badge-success badge-xs"
        title={Enum.join(@item.collection_log_tabs, ", ")}
      >
        {dgettext("bingo", "Collection log")}
      </span>
      <span class="badge badge-ghost badge-xs">
        {if(@item.tradeable,
          do: dgettext("bingo", "Tradeable"),
          else: dgettext("bingo", "Untradeable")
        )}
      </span>
      <span class="badge badge-ghost badge-xs">
        {if(@item.members, do: dgettext("bingo", "Members"), else: dgettext("bingo", "Free to play"))}
      </span>
      <span :if={not @item.obtainable} class="badge badge-soft badge-error badge-xs">
        {dgettext("bingo", "Not in the main game")}
      </span>
    </span>
    """
  end
end
