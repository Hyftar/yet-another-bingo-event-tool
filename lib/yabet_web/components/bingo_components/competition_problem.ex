defmodule YabetWeb.BingoComponents.CompetitionProblem do
  @moduledoc """
  Says that an event's Wise Old Man competition could not be created or kept up to date,
  if that is so. Metric goals would otherwise quietly miss players.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.CoreComponents, only: [icon: 1]

  alias Yabet.Bingo.EventCompetition
  alias YabetWeb.CompetitionCopy

  attr :event, :map, required: true

  def competition_problem(assigns) do
    ~H"""
    <div
      :if={@event.wom_competition_problem && @event.phase != :finished && concerned?(@event)}
      id="competition-problem"
      role="status"
      class="alert alert-warning"
    >
      <.icon name="hero-exclamation-triangle" class="size-5" />
      <span>
        <%= if EventCompetition.managed?(@event) do %>
          {dgettext("events", "The Wise Old Man competition is not up to date.")}
        <% else %>
          {dgettext("events", "The Wise Old Man competition was not created.")}
        <% end %>
        {CompetitionCopy.explain(@event.wom_competition_problem)}
      </span>
    </div>
    """
  end

  # Not with a competition that was typed in, which is an answer to the problem.
  defp concerned?(event) do
    is_nil(event.wom_competition_id) or EventCompetition.managed?(event)
  end
end
