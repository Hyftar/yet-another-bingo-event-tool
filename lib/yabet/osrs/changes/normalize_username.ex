defmodule Yabet.Osrs.Changes.NormalizeUsername do
  @moduledoc """
  Forces `:username` through `Yabet.Osrs.Username.normalize/1`.

  WOM already sends the normalized form, but registration accepts whatever a
  player typed into Discord, and a single un-normalized row would silently break
  every name lookup against this account.
  """

  use Ash.Resource.Change

  alias Yabet.Osrs.Username

  @impl Ash.Resource.Change
  def change(changeset, _opts, _context) do
    case Ash.Changeset.fetch_argument_or_change(changeset, :username) do
      {:ok, username} when is_binary(username) ->
        Ash.Changeset.force_change_attribute(changeset, :username, Username.normalize(username))

      _not_set ->
        changeset
    end
  end
end
