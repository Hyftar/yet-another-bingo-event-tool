defmodule YabetWeb.BingoComponents.TeamComparison do
  @moduledoc "What the average player of each team looks like, side by side."
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.BingoComponents.Measure, only: [measure: 1]

  alias Yabet.Bingo.Roster

  attr :roster, Roster, required: true

  def team_comparison(assigns) do
    ~H"""
    <section class="rounded-box border border-base-300 bg-base-100">
      <p id="team-comparison-note" class="px-3 pt-3 text-sm text-base-content/60">
        {dgettext(
          "teams",
          "Average per player, and how far that is from everybody in the event. The boss percentage compares kills boss by boss, so every boss weighs the same."
        )}
      </p>
      <div class="overflow-x-auto">
        <table id="team-comparison" class="table table-sm" aria-describedby="team-comparison-note">
          <thead>
            <tr>
              <th>{dgettext("bingo", "Team")}</th>
              <th class="text-right">{dgettext("bingo", "Players")}</th>
              <th class="text-right">{dgettext("teams", "Total level")}</th>
              <th class="text-right">{dgettext("teams", "Overall exp")}</th>
              <th class="text-right">{dgettext("teams", "Combat")}</th>
              <th class="text-right">{dgettext("teams", "Boss KC")}</th>
              <th class="text-right">{dgettext("teams", "Active days")}</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={entry <- @roster.teams} id={"compare-#{entry.team.id}"}>
              <td class="font-medium">{entry.team.team_name}</td>
              <td class="text-right tabular-nums">{length(entry.players)}</td>
              <td :for={measure <- measures()} class="text-right">
                <.measure of={measure} measures={entry.averages} typical={@roster.averages} />
              </td>
            </tr>
          </tbody>
          <tfoot>
            <tr>
              <th>{dgettext("teams", "Everybody")}</th>
              <td class="text-right tabular-nums">{length(Roster.players(@roster))}</td>
              <td :for={measure <- measures()} class="text-right">
                <.measure of={measure} measures={@roster.averages} />
              </td>
            </tr>
          </tfoot>
        </table>
      </div>
    </section>
    """
  end

  defp measures, do: [:total_level, :overall_experience, :combat_level, :boss_kills, :active_days]
end
