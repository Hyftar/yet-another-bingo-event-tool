defmodule Yabet.WOM.Deltas do
  @moduledoc """
  [Deltas API](https://docs.wiseoldman.net/api/deltas/delta-endpoints) helpers.

  For per player gains use `Yabet.WOM.Players.gains/2`, and for a single group's
  gains use `Yabet.WOM.Groups.gained/3`. This module covers the global
  leaderboard, which spans every player WOM tracks.
  """

  alias Yabet.WOM.Client

  @doc """
  Fetches the global gains leaderboard for a `period` and `metric`.

  Supports `:player_type`, `:player_build` and `:country`.
  """
  @spec leaderboard(atom() | String.t(), atom() | String.t(), keyword()) :: Client.result()
  def leaderboard(period, metric, opts \\ []) do
    {params, opts} = Keyword.split(opts, [:player_type, :player_build, :country])
    Client.get("/deltas/leaderboard", [{:period, period}, {:metric, metric} | params], opts)
  end
end
