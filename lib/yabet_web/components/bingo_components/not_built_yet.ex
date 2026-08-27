defmodule YabetWeb.BingoComponents.NotBuiltYet do
  @moduledoc """
  A card whose contents are not implemented yet, so the page still reads as a
  page.
  """
  use Phoenix.Component

  import YabetWeb.CoreComponents, only: [icon: 1]

  @doc """
  Renders the placeholder card. `title` and `note` are translated by the caller.
  """
  attr :title, :string, required: true
  attr :note, :string, required: true

  def not_built_yet(assigns) do
    ~H"""
    <div class="card border border-dashed border-base-300 bg-base-100">
      <div class="card-body gap-2">
        <h3 class="card-title text-base">
          <.icon name="hero-wrench-screwdriver" class="size-4 text-base-content/40" />
          {@title}
        </h3>
        <p class="text-sm text-base-content/60">{@note}</p>
      </div>
    </div>
    """
  end
end
