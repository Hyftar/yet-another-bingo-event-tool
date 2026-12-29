defmodule Yabet.WOM.Competitions do
  @moduledoc """
  [Competitions API](https://docs.wiseoldman.net/api/competitions/competition-endpoints) helpers.

  Read endpoints only. Creating, editing and deleting competitions, and managing
  their participants and teams, all require a verification code and are left out.
  """

  alias Yabet.WOM.Client

  @doc """
  Searches competitions.

  Supports `:title`, `:type`, `:status`, `:metric`, `:limit` and `:offset`.
  """
  @spec search(keyword()) :: Client.result()
  def search(opts \\ []) do
    {params, opts} = Keyword.split(opts, [:title, :type, :status, :metric, :limit, :offset])
    Client.get("/competitions", params, opts)
  end

  @doc """
  Fetches a competition's details, including every participant's progress.

  Supports `:metric` to view a multi-metric competition through a single metric.
  """
  @spec details(integer(), keyword()) :: Client.result()
  def details(id, opts \\ []) do
    {params, opts} = Keyword.split(opts, [:metric])
    Client.get("/competitions/#{id}", params, opts)
  end

  @doc """
  Fetches a competition's standings as CSV. Returns the raw text, not JSON.

  Supports `:metric`, `:team_name` and `:table`.
  """
  @spec csv(integer(), keyword()) :: Client.result()
  def csv(id, opts \\ []) do
    {params, opts} = Keyword.split(opts, [:metric, :team_name, :table])
    Client.get("/competitions/#{id}/csv", params, opts)
  end

  @doc """
  Fetches the gains history of a competition's top participants.

  Supports `:metric` and `:limit`.
  """
  @spec top_history(integer(), keyword()) :: Client.result()
  def top_history(id, opts \\ []) do
    {params, opts} = Keyword.split(opts, [:metric, :limit])
    Client.get("/competitions/#{id}/top-history", params, opts)
  end

  @doc """
  Asks WOM to update every outdated participant of a competition.

  Requires the competition's `verification_code`, which is a secret: see
  `Yabet.Bingo.CompetitionCode`.
  """
  @spec update_all(integer(), String.t()) :: Client.result()
  def update_all(id, verification_code) do
    Client.post("/competitions/#{id}/update-all", %{verificationCode: verification_code})
  end
end
