defmodule Yabet.WOM.Players do
  @moduledoc """
  [Players API](https://docs.wiseoldman.net/api/players/player-endpoints) helpers.

  Every read is cached, see `Yabet.WOM.Client` for the caching options each
  function accepts as its trailing `opts`.
  """

  alias Yabet.WOM.Client

  @type username :: String.t()

  @doc """
  Searches for players whose username starts with `username`.

  Supports `:limit` and `:offset`.
  """
  @spec search(username(), keyword()) :: Client.result()
  def search(username, opts \\ []) do
    {params, opts} = Keyword.split(opts, [:limit, :offset])
    Client.get("/players/search", [{:username, username} | params], opts)
  end

  @doc "Fetches a player's details, including their latest snapshot."
  @spec details(username(), keyword()) :: Client.result()
  def details(username, opts \\ []) do
    Client.get("/players/#{encode(username)}", [], opts)
  end

  @doc "Fetches a player's details by their WOM id."
  @spec details_by_id(integer(), keyword()) :: Client.result()
  def details_by_id(id, opts \\ []) do
    Client.get("/players/id/#{id}", [], opts)
  end

  @doc "Fetches a player's achievements."
  @spec achievements(username(), keyword()) :: Client.result()
  def achievements(username, opts \\ []) do
    Client.get("/players/#{encode(username)}/achievements", [], opts)
  end

  @doc "Fetches a player's progress towards their unfinished achievements."
  @spec achievement_progress(username(), keyword()) :: Client.result()
  def achievement_progress(username, opts \\ []) do
    Client.get("/players/#{encode(username)}/achievements/progress", [], opts)
  end

  @doc """
  Fetches the competitions a player takes part in.

  Supports `:status` (`:upcoming`, `:ongoing` or `:finished`).
  """
  @spec competition_participations(username(), keyword()) :: Client.result()
  def competition_participations(username, opts \\ []) do
    {params, opts} = Keyword.split(opts, [:status])
    Client.get("/players/#{encode(username)}/competitions", params, opts)
  end

  @doc """
  Fetches a player's standings in the competitions matching `status`.

  `status` is one of `:upcoming`, `:ongoing` or `:finished`.
  """
  @spec competition_standings(username(), atom(), keyword()) :: Client.result()
  def competition_standings(username, status, opts \\ []) do
    Client.get("/players/#{encode(username)}/competitions/standings", [status: status], opts)
  end

  @doc """
  Fetches the groups a player belongs to.

  Supports `:limit` and `:offset`.
  """
  @spec group_memberships(username(), keyword()) :: Client.result()
  def group_memberships(username, opts \\ []) do
    {params, opts} = Keyword.split(opts, [:limit, :offset])
    Client.get("/players/#{encode(username)}/groups", params, opts)
  end

  @doc """
  Fetches a player's gains over a period.

  Supports either `:period` (`:five_min`, `:day`, `:week`, `:month`, `:year`) or
  a `:start_date`/`:end_date` pair. This is the endpoint bingo progress is built
  on: the gains are the difference between the two snapshots bounding the range.
  """
  @spec gains(username(), keyword()) :: Client.result()
  def gains(username, opts \\ []) do
    {params, opts} = Keyword.split(opts, [:period, :start_date, :end_date])
    Client.get("/players/#{encode(username)}/gained", params, opts)
  end

  @doc """
  Fetches a player's records.

  Supports `:period` and `:metric`.
  """
  @spec records(username(), keyword()) :: Client.result()
  def records(username, opts \\ []) do
    {params, opts} = Keyword.split(opts, [:period, :metric])
    Client.get("/players/#{encode(username)}/records", params, opts)
  end

  @doc """
  Fetches a player's snapshots.

  Supports `:period` or `:start_date`/`:end_date`, plus `:limit` and `:offset`.
  """
  @spec snapshots(username(), keyword()) :: Client.result()
  def snapshots(username, opts \\ []) do
    {params, opts} = Keyword.split(opts, [:period, :start_date, :end_date, :limit, :offset])
    Client.get("/players/#{encode(username)}/snapshots", params, opts)
  end

  @doc """
  Fetches a player's snapshot timeline for a single `metric`.

  Supports `:period` or `:start_date`/`:end_date`.
  """
  @spec snapshots_timeline(username(), atom() | String.t(), keyword()) :: Client.result()
  def snapshots_timeline(username, metric, opts \\ []) do
    {params, opts} = Keyword.split(opts, [:period, :start_date, :end_date])

    Client.get(
      "/players/#{encode(username)}/snapshots/timeline",
      [{:metric, metric} | params],
      opts
    )
  end

  @doc "Fetches a player's name change history."
  @spec name_changes(username(), keyword()) :: Client.result()
  def name_changes(username, opts \\ []) do
    Client.get("/players/#{encode(username)}/names", [], opts)
  end

  @doc "Fetches a player's archives (previous accounts that held this username)."
  @spec archives(username(), keyword()) :: Client.result()
  def archives(username, opts \\ []) do
    Client.get("/players/#{encode(username)}/archives", [], opts)
  end

  @doc """
  Asks WOM to pull a fresh hiscores snapshot for a player.

  Uncached, and rate limited harder than the reads on WOM's side: a player can
  only be updated once every 60 seconds. Returns the updated `PlayerDetails`, so
  there is no need to follow it up with `details/2`.

  Cached reads for this player are *not* invalidated; pass `force: true` to the
  read that needs to see the new snapshot.
  """
  @spec update(username()) :: Client.result()
  def update(username) do
    Client.post("/players/#{encode(username)}")
  end

  @doc """
  Asks WOM to re-check a player's account type (regular, ironman, hardcore, ...).

  Uncached. Returns `%{"player" => player, "changed" => boolean}`.
  """
  @spec assert_type(username()) :: Client.result()
  def assert_type(username) do
    Client.post("/players/#{encode(username)}/assert-type")
  end

  # Usernames are allowed spaces, which have to survive the trip as %20.
  defp encode(username), do: URI.encode(username, &URI.char_unreserved?/1)
end
