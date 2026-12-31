defmodule YabetWeb.BingoComponents.GoalProgress do
  @moduledoc """
  One goal or group of a tile and everything nested in it, to read rather than to
  edit: what is asked for, and how far a team is.

  `YabetWeb.BingoComponents.RequirementNode` is the one with the settings.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.BingoComponents.ItemName, only: [item_name: 1]
  import YabetWeb.CoreComponents, only: [icon: 1]

  alias Yabet.Osrs.Metric

  attr :node, :map, required: true, doc: "from `Yabet.Bingo.RequirementTree.build/1`"

  attr :statuses, :map,
    default: nil,
    doc: "a team's progress by requirement id, or nil to show only what is asked for"

  def goal_progress(%{node: %{requirement: requirement, children: children}} = assigns) do
    assigns =
      assign(assigns,
        requirement: requirement,
        children: children,
        status: assigns.statuses && assigns.statuses[requirement.id]
      )

    ~H"""
    <div id={"goal-#{@requirement.id}"} data-done={to_string(@status != nil and @status.done?)}>
      <%= if @requirement.kind == :group do %>
        <p class="flex items-center justify-between gap-3 text-sm text-base-content/70">
          <span>{rule(@requirement)}</span>
          <.amount :if={@status} status={@status} />
        </p>
        <div class="mt-2 space-y-3 border-l-2 border-base-300 pl-3">
          <.goal_progress :for={child <- @children} node={child} statuses={@statuses} />
          <p :if={@children == []} class="text-sm text-base-content/60">
            {dgettext("boards", "Nothing in here yet.")}
          </p>
        </div>
      <% else %>
        <div class="flex flex-wrap items-center justify-between gap-x-3 gap-y-1">
          <.goal requirement={@requirement} />
          <.amount :if={@status} status={@status} />
          <span :if={is_nil(@status)} class="text-sm tabular-nums text-base-content/70">
            {number(@requirement.quantity || @requirement.target)}
          </span>
        </div>
        <progress
          :if={@status}
          value={min(@status.current, @status.target)}
          max={@status.target}
          aria-hidden="true"
          class={["progress mt-1 h-1.5", colour(@status)]}
        />
      <% end %>
    </div>
    """
  end

  attr :requirement, :map, required: true

  defp goal(%{requirement: %{kind: :item}} = assigns) do
    ~H"""
    <.item_name item={@requirement.item} />
    """
  end

  defp goal(%{requirement: %{kind: :metric}} = assigns) do
    ~H"""
    <span class="inline-flex min-w-0 items-center gap-2">
      <span class="flex size-7 shrink-0 items-center justify-center">
        <.icon name="hero-chart-bar" class="size-5 text-base-content/60" />
      </span>
      <span class="min-w-0">
        <span class="font-medium">{Metric.label(@requirement.metric)}</span>
        <span class="text-xs text-base-content/60">{unit(Metric.kind(@requirement.metric))}</span>
      </span>
    </span>
    """
  end

  attr :status, :map, required: true

  defp amount(assigns) do
    ~H"""
    <span class="ml-auto inline-flex shrink-0 items-center gap-1 text-sm tabular-nums">
      {number(@status.current)} / {number(@status.target)}
      <span :if={@status.done?} class="inline-flex text-green-600 dark:text-green-500">
        <.icon name="hero-check-circle-solid" class="size-4" />
        <span class="sr-only">{dgettext("boards", "Completed")}</span>
      </span>
    </span>
    """
  end

  defp rule(%{operator: :and}), do: dgettext("boards", "All of these")
  defp rule(%{operator: :or}), do: dgettext("boards", "Any one of these")

  defp rule(%{operator: :count, required_count: count}) do
    dngettext(
      "boards",
      "At least %{count} of these",
      "At least %{count} different ones",
      count || 1
    )
  end

  defp rule(%{operator: :total, required_count: count}) do
    dngettext(
      "boards",
      "At least %{count} of these, duplicates included",
      "At least %{count} of these, duplicates included",
      count || 1
    )
  end

  defp unit(:skill), do: dgettext("boards", "experience, as a team")
  defp unit(:boss), do: dgettext("boards", "kills, as a team")
  defp unit(_activity), do: dgettext("boards", "score, as a team")

  # The board's own green and orange; see `YabetWeb.BingoComponents.SlimBoard`.
  defp colour(%{done?: true}), do: "text-green-500"
  defp colour(_status), do: "text-orange-500"

  # In full: a rounded "10M / 10M" would look done before it is.
  defp number(value) do
    Yabet.Cldr.Number.to_string!(value, locale: Gettext.get_locale(YabetWeb.Gettext))
  end
end
