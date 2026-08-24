defmodule Yabet.Osrs.Preparations.NormalizeUsernameArg do
  @moduledoc """
  Runs a read action's `:username` argument through `Yabet.Osrs.Username.normalize/1`
  before the filter sees it.

  Stored usernames are always normalized, so the argument has to be too. Doing it
  here rather than inside each filter keeps the filters declarative and lets
  callers pass whatever a player typed into Discord.
  """

  use Ash.Resource.Preparation

  alias Yabet.Osrs.Username

  @impl Ash.Resource.Preparation
  def prepare(query, opts, _context) do
    argument = Keyword.get(opts, :argument, :username)

    case Ash.Query.fetch_argument(query, argument) do
      {:ok, username} when is_binary(username) ->
        Ash.Query.set_argument(query, argument, Username.normalize(username))

      _not_given ->
        query
    end
  end
end
