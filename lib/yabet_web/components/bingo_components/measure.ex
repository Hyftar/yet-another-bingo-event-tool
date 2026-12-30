defmodule YabetWeb.BingoComponents.Measure do
  @moduledoc """
  One number from `Yabet.Bingo.Roster`, such as a total level or an average of them,
  and optionally how far it is from what is typical.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  alias Yabet.Osrs.Activity
  alias Yabet.Utils.Gp

  @doc """
  ## Examples

      <.measure of={:total_level} measures={player.measures} />
      <.measure of={:total_level} measures={team.averages} typical={@roster.averages} />

  """
  attr :of, :atom,
    required: true,
    values: [:total_level, :overall_experience, :combat_level, :boss_kills, :active_days]

  attr :measures, :map, required: true
  attr :typical, :map, default: nil, doc: "measures to compare with, for a percentage"

  def measure(assigns) do
    assigns = assign(assigns, :difference, difference(assigns))

    ~H"""
    <span class="inline-flex flex-col items-end tabular-nums">
      <span class="whitespace-nowrap">{format(@of, @measures[@of])}</span>
      <span :if={@difference} class="text-xs text-base-content/60">{@difference}</span>
    </span>
    """
  end

  # In full where that is short enough, or "1.6K" would hide what sets teams apart.
  defp format(:active_days, nil), do: dgettext("teams", "Unknown")
  defp format(_measure, nil), do: "--"

  defp format(:active_days, value) do
    dgettext("teams", "%{count} of %{days}", count: round(value), days: Activity.window())
  end

  defp format(:overall_experience, value), do: value |> round() |> Gp.format()
  defp format(_measure, value) when value >= 100_000, do: value |> round() |> Gp.format()
  defp format(_measure, value), do: value |> round() |> Integer.to_string()

  # Kills are compared boss by boss, which their plain total does not show.
  defp difference(%{of: :boss_kills} = assigns), do: difference(assigns, :boss_score)
  defp difference(%{of: measure} = assigns), do: difference(assigns, measure)

  defp difference(%{typical: %{} = typical, measures: measures}, measure) do
    case {measures[measure], typical[measure]} do
      {value, average} when is_number(value) and is_number(average) and average > 0 ->
        percentage(round((value / average - 1) * 100))

      _unknown ->
        nil
    end
  end

  defp difference(_assigns, _measure), do: nil

  defp percentage(0), do: dgettext("teams", "average")

  defp percentage(percent) when percent > 0,
    do: dgettext("teams", "+%{percent}%", percent: percent)

  defp percentage(percent), do: dgettext("teams", "-%{percent}%", percent: -percent)
end
