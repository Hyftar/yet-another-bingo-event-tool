defmodule Yabet.WOM.Names do
  @moduledoc """
  [Name changes API](https://docs.wiseoldman.net/api/name-changes/name-endpoints) helpers.
  """

  alias Yabet.WOM.Client

  @doc """
  Fetches the name changes whose old or new name starts with `username`, newest first.

  Pending and denied ones too, unlike `Yabet.WOM.Players.name_changes/2`. Supports
  `:status` (`:pending`, `:approved` or `:denied`), `:limit` and `:offset`.
  """
  @spec search(String.t(), keyword()) :: Client.result()
  def search(username, opts \\ []) do
    {params, opts} = Keyword.split(opts, [:status, :limit, :offset])
    Client.get("/names", [{:username, username} | params], opts)
  end

  @doc "Reports that a player has changed names. WOM reviews it before it counts."
  @spec submit(String.t(), String.t()) :: Client.result()
  def submit(old_name, new_name) do
    Client.post("/names", %{oldName: old_name, newName: new_name})
  end
end
