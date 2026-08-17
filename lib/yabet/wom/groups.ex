defmodule Yabet.WOM.Groups do
  @moduledoc """
  [Groups API](https://docs.wiseoldman.net/api/groups/group-endpoints) helpers.

  Read endpoints only. The endpoints that mutate a group (create, edit, delete,
  add/remove members, change roles) all require the group's verification code
  and are deliberately left out.
  """

  alias Yabet.WOM.Client

  @doc """
  Searches groups by name.

  Supports `:name`, `:limit` and `:offset`.
  """
  @spec search(keyword()) :: Client.result()
  def search(opts \\ []) do
    {params, opts} = Keyword.split(opts, [:name, :limit, :offset])
    Client.get("/groups", params, opts)
  end

  @doc "Fetches a group's details, including its full membership list."
  @spec details(integer(), keyword()) :: Client.result()
  def details(id, opts \\ []) do
    Client.get("/groups/#{id}", [], opts)
  end

  @doc """
  Fetches a group's competitions.

  Supports `:limit` and `:offset`.
  """
  @spec competitions(integer(), keyword()) :: Client.result()
  def competitions(id, opts \\ []) do
    {params, opts} = Keyword.split(opts, [:limit, :offset])
    Client.get("/groups/#{id}/competitions", params, opts)
  end

  @doc """
  Fetches a group's gains leaderboard for a single `metric`.

  Supports `:period` or `:start_date`/`:end_date`, plus `:limit` and `:offset`.
  """
  @spec gained(integer(), atom() | String.t(), keyword()) :: Client.result()
  def gained(id, metric, opts \\ []) do
    {params, opts} = Keyword.split(opts, [:period, :start_date, :end_date, :limit, :offset])
    Client.get("/groups/#{id}/gained", [{:metric, metric} | params], opts)
  end

  @doc """
  Fetches every member's gains across all metrics in one request.

  Supports `:period` or `:start_date`/`:end_date`. One call here replaces one
  `gained/3` call per metric, which matters a lot against a 20 requests per
  minute budget.
  """
  @spec bulk_gained(integer(), keyword()) :: Client.result()
  def bulk_gained(id, opts \\ []) do
    {params, opts} = Keyword.split(opts, [:period, :start_date, :end_date])
    Client.get("/groups/#{id}/bulk-gained", params, opts)
  end

  @doc """
  Fetches a group's recent achievements.

  Supports `:limit` and `:offset`.
  """
  @spec achievements(integer(), keyword()) :: Client.result()
  def achievements(id, opts \\ []) do
    {params, opts} = Keyword.split(opts, [:limit, :offset])
    Client.get("/groups/#{id}/achievements", params, opts)
  end

  @doc """
  Fetches a group's record leaderboard for a `period` and `metric`.

  Supports `:limit` and `:offset`.
  """
  @spec records(integer(), atom() | String.t(), atom() | String.t(), keyword()) :: Client.result()
  def records(id, period, metric, opts \\ []) do
    {params, opts} = Keyword.split(opts, [:limit, :offset])
    Client.get("/groups/#{id}/records", [{:period, period}, {:metric, metric} | params], opts)
  end

  @doc "Fetches a group's hiscores for a single `metric`."
  @spec hiscores(integer(), atom() | String.t(), keyword()) :: Client.result()
  def hiscores(id, metric, opts \\ []) do
    Client.get("/groups/#{id}/hiscores", [metric: metric], opts)
  end

  @doc "Fetches the latest snapshot of every group member, across all metrics."
  @spec bulk_hiscores(integer(), keyword()) :: Client.result()
  def bulk_hiscores(id, opts \\ []) do
    Client.get("/groups/#{id}/bulk-hiscores", [], opts)
  end

  @doc """
  Fetches a group's name changes.

  Supports `:limit` and `:offset`.
  """
  @spec name_changes(integer(), keyword()) :: Client.result()
  def name_changes(id, opts \\ []) do
    {params, opts} = Keyword.split(opts, [:limit, :offset])
    Client.get("/groups/#{id}/name-changes", params, opts)
  end

  @doc "Fetches a group's statistics."
  @spec statistics(integer(), keyword()) :: Client.result()
  def statistics(id, opts \\ []) do
    Client.get("/groups/#{id}/statistics", [], opts)
  end

  @doc """
  Fetches a group's member activity (joins, leaves, role changes).

  Supports `:limit` and `:offset`.
  """
  @spec activity(integer(), keyword()) :: Client.result()
  def activity(id, opts \\ []) do
    {params, opts} = Keyword.split(opts, [:limit, :offset])
    Client.get("/groups/#{id}/activity", params, opts)
  end

  @doc "Fetches a group's members as CSV. Returns the raw text, not JSON."
  @spec csv(integer(), keyword()) :: Client.result()
  def csv(id, opts \\ []) do
    Client.get("/groups/#{id}/csv", [], opts)
  end

  @doc """
  Asks WOM to update every outdated member of a group.

  Uncached, and requires the group's `verification_code`. WOM queues the updates
  and returns immediately, so members trickle in over the following minutes
  rather than being fresh when this returns.
  """
  @spec update_all(integer(), String.t()) :: Client.result()
  def update_all(id, verification_code) do
    Client.post("/groups/#{id}/update-all", %{verificationCode: verification_code})
  end
end
