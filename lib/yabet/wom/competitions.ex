defmodule Yabet.WOM.Competitions do
  @moduledoc """
  [Competitions API](https://docs.wiseoldman.net/api/competitions/competition-endpoints) helpers.

  Changing a competition takes its verification code, a secret: see
  `Yabet.Bingo.CompetitionCode`. For one that belongs to a group that is the code of the
  group, not the one WOM answers its creation with.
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

  Supports `:metrics`, a list, to view it through those instead of its own. All of them
  come in the one answer, so do not ask for one at a time. Read what somebody gained with
  `Yabet.WOM.Participation.gained/2`.
  """
  @spec details(integer(), keyword()) :: Client.result()
  def details(id, opts \\ []) do
    {params, opts} = Keyword.split(opts, [:metrics])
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

  Requires the competition's `verification_code`.
  """
  @spec update_all(integer(), String.t()) :: Client.result()
  def update_all(id, verification_code) do
    Client.post("/competitions/#{id}/update-all", %{verificationCode: verification_code})
  end

  @doc """
  Creates a competition. `attrs` are WOM's own fields, camelCase and all.

  Answers with the `"competition"` and a `"verificationCode"`. Both dates have to be in
  the future, which `edit/3` does not insist on.
  """
  @spec create(map()) :: Client.result()
  def create(attrs), do: Client.post("/competitions", attrs)

  @doc """
  Changes the given fields of a competition. `:teams` replaces every team there is.

  Answers with the details of the competition.
  """
  @spec edit(integer(), map(), String.t()) :: Client.result()
  def edit(id, attrs, verification_code) do
    Client.put("/competitions/#{id}", Map.put(attrs, :verificationCode, verification_code))
  end

  @doc "Deletes a competition, for good."
  @spec delete(integer(), String.t()) :: Client.result()
  def delete(id, verification_code) do
    Client.delete("/competitions/#{id}", %{verificationCode: verification_code})
  end
end
