defmodule YabetWeb.BingoComponents.EmptyState do
  @moduledoc """
  A dashed box for a list that has nothing in it.
  """
  use Phoenix.Component

  import YabetWeb.CoreComponents, only: [icon: 1]

  @doc """
  Renders the empty state. `title` and the inner block are translated by the
  caller.
  """
  attr :title, :string, required: true
  attr :icon, :string, default: "hero-inbox"
  slot :inner_block

  def empty_state(assigns) do
    ~H"""
    <div class="rounded-box border border-dashed border-base-300 px-6 py-12 text-center">
      <.icon name={@icon} class="mx-auto size-8 text-base-content/30" />
      <p class="mt-3 font-medium">{@title}</p>
      <p class="mt-1 text-sm text-base-content/60">{render_slot(@inner_block)}</p>
    </div>
    """
  end
end
