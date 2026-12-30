defmodule YabetWeb.BingoComponents.BalanceForm do
  @moduledoc """
  What balancing teams goes by, and the button that does it.

  Sends `configure-balancing` as it is changed and `balance-teams` when submitted.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.CoreComponents, only: [button: 1, input: 1]

  alias Yabet.Bingo.Roster
  alias Yabet.Osrs.Activity
  alias Yabet.Osrs.Metric

  @listed_bosses 6

  attr :event, :map, required: true
  attr :roster, Roster, required: true
  attr :team_count, :integer, required: true
  attr :players, :atom, required: true, values: [:everyone, :unplaced]

  def balance_form(assigns) do
    assigns =
      assign(assigns, :weightless?, Enum.all?(weights(assigns.event), &(elem(&1, 2) == 0)))

    ~H"""
    <section class="card border border-base-300 bg-base-100">
      <form
        id="balance-form"
        class="card-body gap-4"
        phx-change="configure-balancing"
        phx-submit="balance-teams"
      >
        <div>
          <h3 class="card-title text-base">{dgettext("teams", "Auto balance")}</h3>
          <p class="text-sm text-base-content/60">
            {dgettext(
              "teams",
              "Spreads the players so that the teams come out about equally strong. The weights say what matters more; at 0 it is ignored."
            )}
          </p>
        </div>

        <div class="grid gap-x-6 gap-y-3 sm:grid-cols-2 lg:grid-cols-4">
          <label :for={{field, label, value} <- weights(@event)} class="block space-y-2">
            <span class="flex justify-between text-sm">
              <span>{label}</span>
              <span id={"#{field}-value"} class="font-semibold tabular-nums">{value}</span>
            </span>
            <input
              type="range"
              id={field}
              name={"balance[#{field}]"}
              value={value}
              min="0"
              max="10"
              class="range range-primary range-xs w-full"
              phx-debounce="100"
            />
          </label>
        </div>

        <p id="activity-hint" class="text-xs text-base-content/60">
          {dgettext(
            "teams",
            "Activity is on how many of the last %{days} days somebody gained experience, according to Wise Old Man. It is only a guess at how much they will play.",
            days: Activity.window()
          )}
        </p>

        <div>
          <.input
            type="checkbox"
            id="balance_board_bosses_only"
            name="balance[balance_board_bosses_only]"
            value={@event.balance_board_bosses_only}
            label={dgettext("teams", "Only count bosses that are on the board")}
          />
          <p id="counted-bosses" class="text-xs text-base-content/60">
            {counted_bosses(@event, @roster)}
          </p>
        </div>

        <div class="flex flex-wrap items-end gap-4">
          <div class="w-32">
            <.input
              type="number"
              id="balance_team_count"
              name="balance[team_count]"
              value={@team_count}
              required
              min={max(length(@roster.teams), 2)}
              label={dgettext("teams", "Number of teams")}
            />
          </div>
          <div class="w-72">
            <.input
              type="select"
              id="balance_players"
              name="balance[players]"
              value={@players}
              label={dgettext("teams", "Players to place")}
              options={[
                {dgettext("teams", "Everybody, from scratch"), :everyone},
                {dgettext("teams", "Only those without a team"), :unplaced}
              ]}
            />
          </div>
          <div class="mb-2">
            <.button
              id="balance-teams"
              variant="primary"
              disabled={@weightless?}
              data-confirm={if(@event.phase == :running and @players == :everyone, do: warning())}
            >
              {dgettext("teams", "Balance teams")}
            </.button>
          </div>
        </div>

        <p :if={@weightless?} id="weightless" class="text-sm text-warning">
          {dgettext("teams", "Give at least one of them a weight.")}
        </p>
      </form>
    </section>
    """
  end

  defp weights(event) do
    [
      {:balance_level_weight, dgettext("teams", "Total level and exp"),
       event.balance_level_weight},
      {:balance_combat_weight, dgettext("teams", "Combat level"), event.balance_combat_weight},
      {:balance_boss_weight, dgettext("teams", "Boss KC"), event.balance_boss_weight},
      {:balance_activity_weight, dgettext("teams", "Activity"), event.balance_activity_weight}
    ]
  end

  defp warning do
    dgettext(
      "teams",
      "This event is being played. Skill and boss gains follow players to their new team, but drops they already submitted do not. Balance everybody anyway?"
    )
  end

  defp counted_bosses(%{balance_board_bosses_only: false}, _roster) do
    dgettext("teams", "Every boss counts.")
  end

  defp counted_bosses(_event, %{board_bosses: []}) do
    dgettext("teams", "There are no bosses on the board yet, so every boss counts for now.")
  end

  defp counted_bosses(_event, %{board_bosses: bosses}) do
    names = bosses |> Enum.take(@listed_bosses) |> Enum.map_join(", ", &Metric.label/1)

    case length(bosses) - @listed_bosses do
      more when more > 0 ->
        dngettext("teams", "%{bosses} and %{count} more", "%{bosses} and %{count} more", more,
          bosses: names
        )

      _none ->
        names
    end
  end
end
