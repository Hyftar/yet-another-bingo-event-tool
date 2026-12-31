defmodule YabetWeb.BingoComponents.RequirementNode do
  @moduledoc """
  One goal or group in the tile editor, and everything nested in it.

  The list inside a group carries the `RequirementSortable` hook, and each entry
  the attributes that hook reads; see `assets/js/hooks/requirement_sortable.js`.

  Every setting is a small form of its own that saves on change, sending
  `configure-requirement`. The buttons send `add-group`, `open-add` and
  `remove-requirement`.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.BingoComponents.ItemName, only: [item_name: 1]
  import YabetWeb.BingoComponents.ItemTags, only: [item_tags: 1]
  import YabetWeb.CoreComponents, only: [icon: 1]

  alias Yabet.Osrs.Metric

  attr :node, :map, required: true, doc: "from `Yabet.Bingo.RequirementTree.build/1`"

  attr :statuses, :map,
    default: nil,
    doc: "a team's progress by requirement id, or nil to show the layout alone"

  def requirement_node(%{node: %{requirement: requirement, children: children}} = assigns) do
    assigns =
      assign(assigns,
        requirement: requirement,
        children: children,
        root?: is_nil(requirement.parent_id),
        status: assigns.statuses && assigns.statuses[requirement.id]
      )

    ~H"""
    <div
      id={"requirement-#{@requirement.id}"}
      data-requirement-id={@requirement.id}
      class={[
        "rounded-box border bg-base-100 transition-colors",
        if(@status && @status.done?, do: "border-success", else: "border-base-300")
      ]}
    >
      <div class="flex flex-wrap items-center gap-x-3 gap-y-2 p-3">
        <button
          :if={not @root?}
          type="button"
          data-drag-handle
          class="cursor-grab touch-none text-base-content/40 hover:text-base-content"
          aria-label={dgettext("board", "Drag to reorder")}
        >
          <.icon name="hero-bars-3" class="size-5" />
        </button>

        <.settings requirement={@requirement} children={@children} />

        <div class="ml-auto flex items-center gap-2">
          <span
            :if={@status}
            class={[
              "badge badge-sm tabular-nums",
              if(@status.done?, do: "badge-success", else: "badge-ghost")
            ]}
          >
            {@status.current} / {@status.target}
          </span>
          <button
            :if={not @root?}
            type="button"
            id={"remove-#{@requirement.id}"}
            phx-click="remove-requirement"
            phx-value-id={@requirement.id}
            data-confirm={
              if(@children != [],
                do: dgettext("board", "Remove this group and everything in it?")
              )
            }
            class="btn btn-ghost btn-xs btn-square"
            aria-label={dgettext("board", "Remove")}
          >
            <.icon name="hero-trash" class="size-4" />
          </button>
        </div>
      </div>

      <div
        :if={@requirement.kind == :group}
        class="space-y-3 border-t border-base-200 bg-base-200/40 p-3"
      >
        <div class="relative">
          <div
            id={"children-#{@requirement.id}"}
            data-parent-id={@requirement.id}
            phx-hook="RequirementSortable"
            class="min-h-12 space-y-2"
          >
            <.requirement_node :for={child <- @children} node={child} statuses={@statuses} />
          </div>
          <%!-- Behind the list rather than in it, where Sortable would count it. --%>
          <p
            :if={@children == []}
            class="pointer-events-none absolute inset-0 flex items-center justify-center rounded-box border border-dashed border-base-300 text-sm text-base-content/50"
          >
            {dgettext("board", "Empty. Add a goal, or drag one here.")}
          </p>
        </div>

        <div class="flex flex-wrap gap-2">
          <button
            type="button"
            id={"add-item-#{@requirement.id}"}
            phx-click="open-add"
            phx-value-parent={@requirement.id}
            phx-value-kind="item"
            class="btn btn-xs"
          >
            <.icon name="hero-plus" class="size-3" /> {dgettext("board", "Item")}
          </button>
          <button
            type="button"
            id={"add-metric-#{@requirement.id}"}
            phx-click="open-add"
            phx-value-parent={@requirement.id}
            phx-value-kind="metric"
            class="btn btn-xs"
          >
            <.icon name="hero-plus" class="size-3" /> {dgettext("board", "Metric")}
          </button>
          <button
            type="button"
            id={"add-group-#{@requirement.id}"}
            phx-click="add-group"
            phx-value-parent={@requirement.id}
            class="btn btn-xs"
          >
            <.icon name="hero-plus" class="size-3" /> {dgettext("board", "Group")}
          </button>
        </div>
      </div>
    </div>
    """
  end

  attr :requirement, :map, required: true
  attr :children, :list, required: true

  defp settings(%{requirement: %{kind: :group}} = assigns) do
    ~H"""
    <.settings_form requirement={@requirement}>
      <select
        name="operator"
        class="select select-sm w-auto"
        aria-label={dgettext("board", "How this group is completed")}
      >
        {Phoenix.HTML.Form.options_for_select(operators(), @requirement.operator)}
      </select>
      <input
        :if={@requirement.operator in [:count, :total]}
        type="number"
        name="required_count"
        value={@requirement.required_count}
        min="1"
        phx-debounce="400"
        class="input input-sm w-20"
        aria-label={dgettext("board", "How many are needed")}
      />
    </.settings_form>
    <span
      :if={out_of_reach?(@requirement, @children)}
      class="text-xs text-warning"
    >
      {dgettext("board", "Needs more than the group contains, so it cannot be completed.")}
    </span>
    """
  end

  defp settings(%{requirement: %{kind: :item}} = assigns) do
    ~H"""
    <.item_name item={@requirement.item} />
    <.item_tags item={@requirement.item} />
    <.settings_form requirement={@requirement}>
      <span class="text-sm text-base-content/60">&times;</span>
      <input
        type="number"
        name="quantity"
        value={@requirement.quantity}
        min="1"
        phx-debounce="400"
        class="input input-sm w-20"
        aria-label={dgettext("board", "Quantity")}
      />
    </.settings_form>
    """
  end

  defp settings(%{requirement: %{kind: :metric}} = assigns) do
    ~H"""
    <span class="inline-flex items-center gap-2">
      <span class="flex size-7 items-center justify-center">
        <.icon name="hero-chart-bar" class="size-5 text-base-content/60" />
      </span>
      <span class="font-medium">{Metric.label(@requirement.metric)}</span>
    </span>
    <.settings_form requirement={@requirement}>
      <input
        type="number"
        name="target"
        value={@requirement.target}
        min="1"
        phx-debounce="400"
        class="input input-sm w-36"
        aria-label={dgettext("board", "Target")}
      />
      <span class="text-sm text-base-content/60">{unit(Metric.kind(@requirement.metric))}</span>
    </.settings_form>
    """
  end

  attr :requirement, :map, required: true
  slot :inner_block, required: true

  defp settings_form(assigns) do
    ~H"""
    <form
      id={"configure-#{@requirement.id}"}
      phx-change="configure-requirement"
      phx-submit="configure-requirement"
      class="flex items-center gap-2"
    >
      <input type="hidden" name="requirement_id" value={@requirement.id} />
      {render_slot(@inner_block)}
    </form>
    """
  end

  defp operators do
    [
      {dgettext("board", "All of these"), :and},
      {dgettext("board", "Any one of these"), :or},
      {dgettext("board", "At least this many different ones"), :count},
      {dgettext("board", "At least this many, duplicates included"), :total}
    ]
  end

  defp out_of_reach?(%{operator: :count} = group, children),
    do: group.required_count > length(children)

  # Under `:total` a goal can be reached any number of times, but a group only once.
  defp out_of_reach?(%{operator: :total} = group, children) do
    group.required_count > length(children) and
      Enum.all?(children, &(&1.requirement.kind == :group))
  end

  defp out_of_reach?(_group, _children), do: false

  defp unit(:skill), do: dgettext("board", "experience, as a team")
  defp unit(:boss), do: dgettext("board", "kills, as a team")
  defp unit(_activity), do: dgettext("board", "score, as a team")
end
