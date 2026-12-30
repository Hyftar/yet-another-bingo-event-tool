defmodule YabetWeb.BingoComponents.ItemImage do
  @moduledoc """
  An item's icon, from our own copy of it.

  Decorative: whatever it stands next to has to say what it is.
  """
  use Phoenix.Component

  use Phoenix.VerifiedRoutes,
    endpoint: YabetWeb.Endpoint,
    router: YabetWeb.Router,
    statics: YabetWeb.static_paths()

  attr :file, :string, required: true, doc: "the file name, from an item's `image`"
  attr :class, :any, default: nil
  attr :rest, :global, include: ~w(loading)

  def item_image(assigns) do
    ~H"""
    <img src={~p"/item-images/#{@file}"} alt="" class={@class} {@rest} />
    """
  end
end
