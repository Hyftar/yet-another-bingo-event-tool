defmodule YabetWeb.BingoComponents.SummaryTile do
  @moduledoc """
  A count with a label, for the summary row at the top of a page.
  """
  use Phoenix.Component

  @doc """
  Renders one tile.

  The caller translates `label` and `hint`; they belong to whichever page is
  showing them.
  """
  attr :label, :string, required: true
  attr :value, :any, required: true
  attr :hint, :string, default: nil
  attr :emphasis, :boolean, default: false, doc: "draw attention to a non-zero value"

  def summary_tile(assigns) do
    ~H"""
    <div class={[
      "card border bg-base-100",
      if(@emphasis, do: "border-warning", else: "border-base-300")
    ]}>
      <div class="card-body gap-1 p-5">
        <span class="text-xs font-medium uppercase tracking-wide text-base-content/60">
          {@label}
        </span>
        <span class={["text-3xl font-semibold tabular-nums", @emphasis && "text-warning"]}>
          {@value}
        </span>
        <span :if={@hint} class="text-xs text-base-content/60">{@hint}</span>
      </div>
    </div>
    """
  end
end
