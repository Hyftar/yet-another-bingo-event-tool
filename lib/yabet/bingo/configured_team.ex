defmodule Yabet.Bingo.ConfiguredTeam do
  @moduledoc """
  A change to the settings of a team, held on to so that it can be taken back.

  Only puts back what the change replaced, and only as long as that is still what it was
  changed to. Nothing is stored, so it lasts as long as whoever is holding it.
  """

  alias Yabet.Bingo
  alias Yabet.Bingo.Team

  @settings [
    :discord_channel_id,
    :board_updates,
    :board_updates_cron,
    :board_updates_timezone
  ]

  @enforce_keys [:team, :before]
  defstruct [:team, :before]

  @typedoc "The team as it is after the change, and the settings it replaced."
  @type t :: %__MODULE__{team: Team.t(), before: %{atom() => term()}}

  @doc "What changed from one version of a team to the next, or `nil` if nothing did."
  @spec new(Team.t(), Team.t()) :: t() | nil
  def new(before, team) do
    changed = for key <- @settings, Map.get(before, key) != Map.get(team, key), do: key
    if changed != [], do: %__MODULE__{team: team, before: Map.take(before, changed)}
  end

  @doc "Puts the settings back. A team that is gone has none to put back."
  @spec undo(t(), keyword()) :: :ok | {:error, term()}
  def undo(%__MODULE__{team: team, before: before}, opts \\ []) do
    with {:ok, %{} = current} <-
           Bingo.get_team(team.id, [not_found_error?: false] ++ opts),
         ours =
           Map.filter(before, fn {key, _was} -> Map.get(current, key) == Map.get(team, key) end),
         {:ok, _team} <- Bingo.configure_team(current, ours, opts) do
      :ok
    else
      {:ok, nil} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end
end
