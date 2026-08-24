defmodule Yabet.Accounts.Preparations.HashTokenArg do
  @moduledoc """
  Replaces the raw `:token` argument with its hash, so the filter compares against
  what the column actually stores.
  """

  use Ash.Resource.Preparation

  alias Yabet.Accounts.Invitation

  @impl Ash.Resource.Preparation
  def prepare(query, _opts, _context) do
    case Ash.Query.fetch_argument(query, :token) do
      {:ok, token} when is_binary(token) ->
        Ash.Query.set_argument(query, :token, Invitation.hash_token(token))

      _not_given ->
        query
    end
  end
end
