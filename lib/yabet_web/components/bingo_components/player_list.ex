defmodule YabetWeb.BingoComponents.PlayerList do
  @moduledoc """
  Players with their stats, each with a picker for the team they are on.

  Sends `move-player` with `participant_id` and `team_id`, the latter empty for no
  team.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.BingoComponents.Measure, only: [measure: 1]

  attr :players, :list, required: true, doc: "of `Yabet.Bingo.Roster`"
  attr :teams, :list, required: true, doc: "every team of the event"

  def player_list(assigns) do
    ~H"""
    <div class="overflow-x-auto">
      <table class="table table-sm">
        <thead>
          <tr>
            <th>{dgettext("teams", "Player")}</th>
            <th class="text-right">{dgettext("teams", "Level")}</th>
            <th class="text-right">{dgettext("teams", "Exp")}</th>
            <th class="text-right">{dgettext("teams", "Combat")}</th>
            <th class="text-right">{dgettext("teams", "Boss KC")}</th>
            <th class="text-right">{dgettext("teams", "Active days")}</th>
            <th>{dgettext("bingo", "Team")}</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={player <- @players} id={"player-#{player.participant.id}"}>
            <td class="max-w-48">
              <span class="block truncate font-medium">{name(player.participant)}</span>
              <span class="block truncate text-xs text-base-content/60">
                {accounts(player.participant)}
              </span>
            </td>
            <td
              :for={
                measure <- [
                  :total_level,
                  :overall_experience,
                  :combat_level,
                  :boss_kills,
                  :active_days
                ]
              }
              class="text-right"
            >
              <.measure of={measure} measures={player.measures} />
            </td>
            <td>
              <form id={"move-#{player.participant.id}"} phx-change="move-player">
                <input type="hidden" name="participant_id" value={player.participant.id} />
                <select
                  name="team_id"
                  class="select select-xs w-32"
                  aria-label={
                    dgettext("teams", "Team of %{player}", player: name(player.participant))
                  }
                >
                  {Phoenix.HTML.Form.options_for_select(
                    [{dgettext("teams", "No team"), ""} | Enum.map(@teams, &{&1.team_name, &1.id})],
                    player.participant.team_id
                  )}
                </select>
              </form>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  # A player from before registration went through Discord only has an account.
  defp name(%{discord_username: name}) when name not in [nil, ""], do: name
  defp name(%{accounts: [account | _rest]}), do: account.display_name
  defp name(_participant), do: dgettext("teams", "Unknown player")

  defp accounts(%{accounts: []}), do: dgettext("teams", "No account registered")
  defp accounts(%{accounts: accounts}), do: Enum.map_join(accounts, ", ", & &1.display_name)
end
