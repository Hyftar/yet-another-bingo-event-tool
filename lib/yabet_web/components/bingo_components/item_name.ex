defmodule YabetWeb.BingoComponents.ItemName do
  @moduledoc "An item's icon and name, with its variant when the name alone is ambiguous."
  use Phoenix.Component

  attr :item, Yabet.Osrs.Item, required: true

  def item_name(assigns) do
    ~H"""
    <span class="inline-flex max-w-full min-w-0 items-center gap-2 align-middle">
      <span class="flex size-7 shrink-0 items-center justify-center rounded-field dark:bg-base-content/12">
        <img
          :if={@item.image}
          src={Yabet.Osrs.Wiki.image_url(@item.image)}
          alt=""
          loading="lazy"
          class="max-h-7 max-w-7 object-contain"
        />
      </span>
      <span class="truncate font-medium">{@item.name}</span>
      <span :if={@item.variant} class="truncate text-xs text-base-content/60">{@item.variant}</span>
    </span>
    """
  end
end
